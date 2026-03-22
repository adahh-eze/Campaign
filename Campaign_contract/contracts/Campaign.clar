;; Campaign - Advertising Creative IP Protection
;; Protects campaign concepts, taglines, and strategic frameworks
;; before the pitch deck leaves the room.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER            (err u100))
(define-constant ERR-NOT-FOUND            (err u101))
(define-constant ERR-ALREADY-EXISTS       (err u102))
(define-constant ERR-UNAUTHORIZED         (err u103))
(define-constant ERR-INVALID-PARAMS       (err u104))
(define-constant ERR-ALREADY-LICENSED     (err u105))
(define-constant ERR-NOT-LICENSED         (err u106))
(define-constant ERR-LICENSE-EXPIRED      (err u107))
(define-constant ERR-CAMPAIGN-LOCKED      (err u108))
(define-constant ERR-CAMPAIGN-DISPUTED    (err u109))
(define-constant ERR-DISPUTE-NOT-FOUND    (err u110))
(define-constant ERR-DISPUTE-RESOLVED     (err u111))
(define-constant ERR-INSUFFICIENT-FEE     (err u112))
(define-constant ERR-TRANSFER-FAILED      (err u113))

;; Campaign status codes
(define-constant STATUS-DRAFT      u0)
(define-constant STATUS-REGISTERED u1)
(define-constant STATUS-LICENSED   u2)
(define-constant STATUS-DISPUTED   u3)
(define-constant STATUS-ARCHIVED   u4)

;; Dispute status codes
(define-constant DISPUTE-OPEN      u0)
(define-constant DISPUTE-RESOLVED  u1)
(define-constant DISPUTE-DISMISSED u2)

;; Creative type codes
(define-constant TYPE-CONCEPT    u0)  ;; full campaign concept
(define-constant TYPE-TAGLINE    u1)  ;; tagline / slogan
(define-constant TYPE-FRAMEWORK  u2)  ;; strategic framework
(define-constant TYPE-VISUAL     u3)  ;; visual identity direction
(define-constant TYPE-MIXED      u4)  ;; combination of the above

;; Fee constants (in micro-STX)
(define-constant REGISTRATION-FEE u5000000)   ;; 5 STX
(define-constant DISPUTE-FEE      u2000000)   ;; 2 STX
(define-constant LICENSE-BASE-FEE u1000000)   ;; 1 STX minimum

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Running counter for campaign IDs
(define-data-var next-campaign-id uint u1)

;; Running counter for dispute IDs
(define-data-var next-dispute-id uint u1)

;; Treasury balance tracked separately for auditability
(define-data-var treasury-balance uint u0)

;; Core campaign record
(define-map campaigns
  { campaign-id: uint }
  {
    owner:             principal,
    title:             (string-ascii 128),
    creative-type:     uint,
    ;; SHA-256 fingerprint of the full creative brief / pitch deck
    content-hash:      (buff 32),
    ;; Short public description (safe to reveal)
    description:       (string-ascii 256),
    ;; Optional brand / client name (ascii, no confidential info)
    brand:             (string-ascii 64),
    status:            uint,
    registered-at:     uint,   ;; stacks-block-height at registration
    locked-until:      uint,   ;; block height until which transfers are frozen
    license-count:     uint,
    dispute-count:     uint,
    royalty-rate-bps:  uint    ;; basis points (0-10000) for sublicensing royalties
  }
)

;; Index: owner -> list of campaign IDs (up to 64 per owner)
(define-map owner-campaigns
  { owner: principal }
  { ids: (list 64 uint) }
)

;; License grants
(define-map licenses
  { campaign-id: uint, licensee: principal }
  {
    granted-by:   principal,
    granted-at:   uint,
    expires-at:   uint,   ;; 0 = perpetual
    fee-paid:     uint,
    usage-scope:  (string-ascii 128),
    is-exclusive: bool,
    is-active:    bool
  }
)

;; Dispute records
(define-map disputes
  { dispute-id: uint }
  {
    campaign-id:   uint,
    claimant:      principal,
    respondent:    principal,
    reason:        (string-ascii 256),
    evidence-hash: (buff 32),
    filed-at:      uint,
    resolved-at:   uint,
    status:        uint,
    resolution:    (string-ascii 256),
    arbiter:       (optional principal)
  }
)

;; Approved arbiters
(define-map arbiters
  { arbiter: principal }
  { active: bool, cases-resolved: uint }
)

;; Transfer history per campaign
(define-map transfer-log
  { campaign-id: uint, transfer-index: uint }
  {
    from:           principal,
    to:             principal,
    transferred-at: uint
  }
)

(define-map transfer-counts
  { campaign-id: uint }
  { count: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-campaign-owner (campaign-id uint) (caller principal))
  (match (map-get? campaigns { campaign-id: campaign-id })
    rec (is-eq (get owner rec) caller)
    false
  )
)

(define-private (get-next-campaign-id)
  (let ((current (var-get next-campaign-id)))
    (var-set next-campaign-id (+ current u1))
    current
  )
)

(define-private (get-next-dispute-id)
  (let ((current (var-get next-dispute-id)))
    (var-set next-dispute-id (+ current u1))
    current
  )
)

;; Append a campaign ID to an owner's list (no-op if list is at max capacity)
(define-private (append-owner-campaign (owner principal) (campaign-id uint))
  (let (
    (existing     (default-to { ids: (list) } (map-get? owner-campaigns { owner: owner })))
    (current-list (get ids existing))
  )
    (map-set owner-campaigns
      { owner: owner }
      { ids: (unwrap-panic (as-max-len? (append current-list campaign-id) u64)) }
    )
  )
)

(define-private (record-transfer (campaign-id uint) (from principal) (to principal))
  (let (
    (tc  (default-to { count: u0 } (map-get? transfer-counts { campaign-id: campaign-id })))
    (idx (get count tc))
  )
    (map-set transfer-log
      { campaign-id: campaign-id, transfer-index: idx }
      { from: from, to: to, transferred-at: stacks-block-height }
    )
    (map-set transfer-counts
      { campaign-id: campaign-id }
      { count: (+ idx u1) }
    )
  )
)

(define-private (validate-creative-type (t uint))
  (or (is-eq t TYPE-CONCEPT)
  (or (is-eq t TYPE-TAGLINE)
  (or (is-eq t TYPE-FRAMEWORK)
  (or (is-eq t TYPE-VISUAL)
      (is-eq t TYPE-MIXED)))))
)

(define-private (validate-royalty-rate (bps uint))
  (<= bps u10000)
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; --- Registration ---

;; Register a new campaign concept on-chain.
;; Caller pays REGISTRATION-FEE to anchor the timestamp and fingerprint.
(define-public (register-campaign
    (title            (string-ascii 128))
    (creative-type    uint)
    (content-hash     (buff 32))
    (description      (string-ascii 256))
    (brand            (string-ascii 64))
    (royalty-rate-bps uint)
    (lock-duration    uint)   ;; number of blocks to lock transfers (0 = no lock)
  )
  (begin
    (asserts! (> (len title) u0)                      ERR-INVALID-PARAMS)
    (asserts! (validate-creative-type creative-type)  ERR-INVALID-PARAMS)
    (asserts! (validate-royalty-rate royalty-rate-bps) ERR-INVALID-PARAMS)

    ;; Collect registration fee into contract
    (try! (stx-transfer? REGISTRATION-FEE tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) REGISTRATION-FEE))

    (let (
      (campaign-id  (get-next-campaign-id))
      (locked-until (if (> lock-duration u0)
                      (+ stacks-block-height lock-duration)
                      u0))
    )
      (map-set campaigns
        { campaign-id: campaign-id }
        {
          owner:            tx-sender,
          title:            title,
          creative-type:    creative-type,
          content-hash:     content-hash,
          description:      description,
          brand:            brand,
          status:           STATUS-REGISTERED,
          registered-at:    stacks-block-height,
          locked-until:     locked-until,
          license-count:    u0,
          dispute-count:    u0,
          royalty-rate-bps: royalty-rate-bps
        }
      )
      (append-owner-campaign tx-sender campaign-id)
      (ok campaign-id)
    )
  )
)

;; --- Ownership Transfer ---

;; Transfer campaign ownership to another principal.
;; Blocked while the campaign is locked or under active dispute.
(define-public (transfer-campaign (campaign-id uint) (new-owner principal))
  (let (
    (rec (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get owner rec) tx-sender)               ERR-UNAUTHORIZED)
    (asserts! (not (is-eq new-owner tx-sender))               ERR-INVALID-PARAMS)
    (asserts! (not (is-eq (get status rec) STATUS-DISPUTED))  ERR-CAMPAIGN-DISPUTED)
    (asserts!
      (or (is-eq (get locked-until rec) u0)
          (>= stacks-block-height (get locked-until rec)))
      ERR-CAMPAIGN-LOCKED
    )

    (map-set campaigns
      { campaign-id: campaign-id }
      (merge rec { owner: new-owner })
    )
    (append-owner-campaign new-owner campaign-id)
    (record-transfer campaign-id tx-sender new-owner)
    (ok true)
  )
)

;; --- Licensing ---

;; Grant a license to a licensee principal for a campaign.
;; fee-amount must be >= LICENSE-BASE-FEE. expires-at = 0 means perpetual.
(define-public (grant-license
    (campaign-id  uint)
    (licensee     principal)
    (fee-amount   uint)
    (expires-at   uint)
    (usage-scope  (string-ascii 128))
    (is-exclusive bool)
  )
  (let (
    (rec (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get owner rec) tx-sender)               ERR-UNAUTHORIZED)
    (asserts! (not (is-eq (get status rec) STATUS-DISPUTED))  ERR-CAMPAIGN-DISPUTED)
    (asserts! (not (is-eq (get status rec) STATUS-ARCHIVED))  ERR-UNAUTHORIZED)
    (asserts! (>= fee-amount LICENSE-BASE-FEE)                ERR-INSUFFICIENT-FEE)
    (asserts!
      (is-none (map-get? licenses { campaign-id: campaign-id, licensee: licensee }))
      ERR-ALREADY-LICENSED
    )

    ;; Licensee pays the license fee directly to the campaign owner
    (try! (stx-transfer? fee-amount licensee tx-sender))

    (map-set licenses
      { campaign-id: campaign-id, licensee: licensee }
      {
        granted-by:   tx-sender,
        granted-at:   stacks-block-height,
        expires-at:   expires-at,
        fee-paid:     fee-amount,
        usage-scope:  usage-scope,
        is-exclusive: is-exclusive,
        is-active:    true
      }
    )
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge rec {
        license-count: (+ (get license-count rec) u1),
        status:        STATUS-LICENSED
      })
    )
    (ok true)
  )
)

;; Revoke an active license (owner only).
(define-public (revoke-license (campaign-id uint) (licensee principal))
  (let (
    (rec     (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
    (lic-rec (unwrap! (map-get? licenses { campaign-id: campaign-id, licensee: licensee })
                      ERR-NOT-LICENSED))
  )
    (asserts! (is-eq (get owner rec) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (get is-active lic-rec)           ERR-NOT-LICENSED)

    (map-set licenses
      { campaign-id: campaign-id, licensee: licensee }
      (merge lic-rec { is-active: false })
    )
    (ok true)
  )
)

;; --- Disputes ---

;; File a dispute against a campaign.
;; Claimant pays DISPUTE-FEE held in the contract treasury.
(define-public (file-dispute
    (campaign-id   uint)
    (reason        (string-ascii 256))
    (evidence-hash (buff 32))
  )
  (let (
    (rec (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (not (is-eq tx-sender (get owner rec)))         ERR-UNAUTHORIZED)
    (asserts! (not (is-eq (get status rec) STATUS-DISPUTED))  ERR-CAMPAIGN-DISPUTED)
    (asserts! (not (is-eq (get status rec) STATUS-ARCHIVED))  ERR-UNAUTHORIZED)
    (asserts! (> (len reason) u0)                             ERR-INVALID-PARAMS)

    ;; Collect dispute fee
    (try! (stx-transfer? DISPUTE-FEE tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) DISPUTE-FEE))

    (let ((dispute-id (get-next-dispute-id)))
      (map-set disputes
        { dispute-id: dispute-id }
        {
          campaign-id:   campaign-id,
          claimant:      tx-sender,
          respondent:    (get owner rec),
          reason:        reason,
          evidence-hash: evidence-hash,
          filed-at:      stacks-block-height,
          resolved-at:   u0,
          status:        DISPUTE-OPEN,
          resolution:    "",
          arbiter:       none
        }
      )
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge rec {
          status:        STATUS-DISPUTED,
          dispute-count: (+ (get dispute-count rec) u1)
        })
      )
      (ok dispute-id)
    )
  )
)

;; Resolve a dispute (approved arbiter only).
;; outcome: true = claimant prevails (ownership transfers to claimant),
;;          false = respondent prevails (original owner retains ownership).
(define-public (resolve-dispute
    (dispute-id uint)
    (outcome    bool)
    (resolution (string-ascii 256))
  )
  (let (
    (arb-rec     (unwrap! (map-get? arbiters { arbiter: tx-sender }) ERR-UNAUTHORIZED))
    (disp-rec    (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
    (campaign-id (get campaign-id disp-rec))
    (camp-rec    (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (get active arb-rec)                       ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status disp-rec) DISPUTE-OPEN) ERR-DISPUTE-RESOLVED)
    (asserts! (> (len resolution) u0)                    ERR-INVALID-PARAMS)

    ;; Update dispute record
    (map-set disputes
      { dispute-id: dispute-id }
      (merge disp-rec {
        status:      (if outcome DISPUTE-RESOLVED DISPUTE-DISMISSED),
        resolved-at: stacks-block-height,
        resolution:  resolution,
        arbiter:     (some tx-sender)
      })
    )

    ;; Apply outcome: claimant prevails -> transfer ownership; respondent prevails -> restore status
    (if outcome
      (begin
        (map-set campaigns
          { campaign-id: campaign-id }
          (merge camp-rec {
            owner:  (get claimant disp-rec),
            status: STATUS-REGISTERED
          })
        )
        (record-transfer campaign-id (get owner camp-rec) (get claimant disp-rec))
      )
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge camp-rec { status: STATUS-REGISTERED })
      )
    )

    ;; Increment arbiter resolved-case counter
    (map-set arbiters
      { arbiter: tx-sender }
      (merge arb-rec { cases-resolved: (+ (get cases-resolved arb-rec) u1) })
    )
    (ok true)
  )
)

;; --- Archive ---

;; Owner may archive their own campaign (irreversible).
;; Archived campaigns cannot be licensed, disputed, or transferred.
(define-public (archive-campaign (campaign-id uint))
  (let (
    (rec (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get owner rec) tx-sender)               ERR-UNAUTHORIZED)
    (asserts! (not (is-eq (get status rec) STATUS-DISPUTED))  ERR-CAMPAIGN-DISPUTED)
    (asserts! (not (is-eq (get status rec) STATUS-ARCHIVED))  ERR-UNAUTHORIZED)

    (map-set campaigns
      { campaign-id: campaign-id }
      (merge rec { status: STATUS-ARCHIVED })
    )
    (ok true)
  )
)

;; --- Metadata Update ---

;; Owner may update public description and brand fields at any time
;; (except when archived). Title and content-hash are immutable.
(define-public (update-metadata
    (campaign-id uint)
    (description (string-ascii 256))
    (brand       (string-ascii 64))
  )
  (let (
    (rec (unwrap! (map-get? campaigns { campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get owner rec) tx-sender)               ERR-UNAUTHORIZED)
    (asserts! (not (is-eq (get status rec) STATUS-ARCHIVED))  ERR-UNAUTHORIZED)

    (map-set campaigns
      { campaign-id: campaign-id }
      (merge rec { description: description, brand: brand })
    )
    (ok true)
  )
)

;; --- Arbiter Management (contract owner only) ---

(define-public (add-arbiter (arbiter principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (map-set arbiters
      { arbiter: arbiter }
      { active: true, cases-resolved: u0 }
    )
    (ok true)
  )
)

(define-public (deactivate-arbiter (arbiter principal))
  (let (
    (arb-rec (unwrap! (map-get? arbiters { arbiter: arbiter }) ERR-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (map-set arbiters
      { arbiter: arbiter }
      (merge arb-rec { active: false })
    )
    (ok true)
  )
)

;; --- Treasury Withdrawal (contract owner only) ---

(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner)                     ERR-NOT-OWNER)
    (asserts! (<= amount (var-get treasury-balance))  ERR-INSUFFICIENT-FEE)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-campaign-owner (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    rec  (some (get owner rec))
    none
  )
)

(define-read-only (get-campaign-status (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    rec  (some (get status rec))
    none
  )
)

(define-read-only (get-license (campaign-id uint) (licensee principal))
  (map-get? licenses { campaign-id: campaign-id, licensee: licensee })
)

;; Returns true only when a license exists, is active, and has not expired.
(define-read-only (is-license-valid (campaign-id uint) (licensee principal))
  (match (map-get? licenses { campaign-id: campaign-id, licensee: licensee })
    lic (and
          (get is-active lic)
          (or
            (is-eq (get expires-at lic) u0)
            (< stacks-block-height (get expires-at lic))
          )
        )
    false
  )
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-owner-campaigns (owner principal))
  (default-to { ids: (list) } (map-get? owner-campaigns { owner: owner }))
)

(define-read-only (get-transfer-history (campaign-id uint) (transfer-index uint))
  (map-get? transfer-log { campaign-id: campaign-id, transfer-index: transfer-index })
)

(define-read-only (get-transfer-count (campaign-id uint))
  (default-to { count: u0 } (map-get? transfer-counts { campaign-id: campaign-id }))
)

(define-read-only (get-arbiter-info (arbiter principal))
  (map-get? arbiters { arbiter: arbiter })
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-next-ids)
  {
    next-campaign-id: (var-get next-campaign-id),
    next-dispute-id:  (var-get next-dispute-id)
  }
)

;; Verify that a given hash matches the on-chain content fingerprint.
;; Proves authorship without revealing the full creative brief.
(define-read-only (verify-content-hash (campaign-id uint) (proposed-hash (buff 32)))
  (match (map-get? campaigns { campaign-id: campaign-id })
    rec  (is-eq (get content-hash rec) proposed-hash)
    false
  )
)

;; Returns true if the campaign transfer lock has expired or was never set.
(define-read-only (is-transferable (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    rec  (or
           (is-eq (get locked-until rec) u0)
           (>= stacks-block-height (get locked-until rec))
         )
    false
  )
)
