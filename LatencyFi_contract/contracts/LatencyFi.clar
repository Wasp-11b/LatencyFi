;; LatencyFi
;; Tracks edge-compute infrastructure buildout, 5G densification,
;; and low-latency network capex on the Stacks blockchain.

;; ---------------------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-UNAUTHORIZED          (err u103))
(define-constant ERR-INVALID-AMOUNT        (err u104))
(define-constant ERR-INVALID-STATUS        (err u105))
(define-constant ERR-INVALID-PARAMS        (err u106))
(define-constant ERR-MILESTONE-NOT-DUE     (err u107))
(define-constant ERR-PROJECT-CLOSED        (err u108))
(define-constant ERR-INSUFFICIENT-FUNDS    (err u109))
(define-constant ERR-ALREADY-VOTED         (err u110))
(define-constant ERR-VOTING-CLOSED         (err u111))

;; Infrastructure type identifiers
(define-constant INFRA-EDGE-COMPUTE   u1)
(define-constant INFRA-5G-SMALL-CELL  u2)
(define-constant INFRA-5G-MACRO       u3)
(define-constant INFRA-FIBER-BACKHAUL u4)
(define-constant INFRA-NETWORK-SWITCH u5)

;; Project status codes
(define-constant STATUS-PROPOSED   u1)
(define-constant STATUS-ACTIVE     u2)
(define-constant STATUS-PAUSED     u3)
(define-constant STATUS-COMPLETED  u4)
(define-constant STATUS-CANCELLED  u5)

;; Milestone status codes
(define-constant MILESTONE-PENDING   u1)
(define-constant MILESTONE-IN-REVIEW u2)
(define-constant MILESTONE-APPROVED  u3)
(define-constant MILESTONE-REJECTED  u4)

;; Governance
(define-constant PROPOSAL-VOTING-PERIOD u1440) ;; ~10 days in blocks
(define-constant PROPOSAL-QUORUM        u10)   ;; 10% of total stake

;; ---------------------------------------------------------------------------
;; Data variables
;; ---------------------------------------------------------------------------

(define-data-var project-nonce    uint u0)
(define-data-var milestone-nonce  uint u0)
(define-data-var proposal-nonce   uint u0)
(define-data-var total-staked     uint u0)
(define-data-var protocol-fee-bps uint u50) ;; 0.5% default fee

;; ---------------------------------------------------------------------------
;; Data maps
;; ---------------------------------------------------------------------------

;; Core infrastructure project registry
(define-map projects
  { project-id: uint }
  {
    name:              (string-ascii 80),
    description:       (string-ascii 256),
    infra-type:        uint,
    region:            (string-ascii 64),
    operator:          principal,
    total-capex:       uint,   ;; in micro-STX
    funded-amount:     uint,
    released-amount:   uint,
    status:            uint,
    created-at:        uint,
    updated-at:        uint,
    latency-target-ms: uint,   ;; target latency improvement in milliseconds
    coverage-sqkm:     uint    ;; coverage area in square kilometers
  }
)

;; Per-project investor balances
(define-map investor-balances
  { project-id: uint, investor: principal }
  { amount: uint }
)

;; Milestones tied to projects
(define-map milestones
  { milestone-id: uint }
  {
    project-id:   uint,
    title:        (string-ascii 80),
    description:  (string-ascii 256),
    release-bps:  uint,   ;; basis points of total-capex to release on approval
    due-block:    uint,
    status:       uint,
    submitted-at: uint,
    reviewed-at:  uint,
    reviewer:     principal
  }
)

;; Milestone count per project
(define-map project-milestone-count
  { project-id: uint }
  { count: uint }
)

;; Operator registry - verified infrastructure operators
(define-map operators
  { operator: principal }
  {
    name:             (string-ascii 80),
    registered-at:    uint,
    verified:         bool,
    total-projects:   uint,
    reputation-score: uint  ;; 0-1000 scale
  }
)

;; Stake tracking for governance
(define-map stakes
  { staker: principal }
  {
    amount:     uint,
    staked-at:  uint,
    lock-until: uint
  }
)

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer:        principal,
    title:           (string-ascii 80),
    description:     (string-ascii 256),
    action-type:     (string-ascii 32),
    param-uint:      uint,
    param-principal: (optional principal),
    votes-for:       uint,
    votes-against:   uint,
    created-at:      uint,
    ends-at:         uint,
    executed:        bool
  }
)

;; Vote ledger to prevent double-voting
(define-map votes
  { proposal-id: uint, voter: principal }
  { support: bool, weight: uint }
)

;; Performance metrics reported by operators
(define-map performance-reports
  { project-id: uint, report-index: uint }
  {
    reported-at:       uint,
    reporter:          principal,
    actual-latency-ms: uint,
    uptime-bps:        uint,  ;; basis points - 10000 = 100%
    nodes-online:      uint,
    notes:             (string-ascii 256)
  }
)

(define-map project-report-count
  { project-id: uint }
  { count: uint }
)

;; Protocol treasury balance (fees collected)
(define-data-var treasury-balance uint u0)

;; ---------------------------------------------------------------------------
;; Private helpers
;; ---------------------------------------------------------------------------

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (project-exists (project-id uint))
  (is-some (map-get? projects { project-id: project-id }))
)

(define-private (get-project-status (project-id uint))
  (default-to u0
    (get status (map-get? projects { project-id: project-id })))
)

(define-private (is-project-operator (project-id uint) (caller principal))
  (match (map-get? projects { project-id: project-id })
    proj (is-eq (get operator proj) caller)
    false
  )
)

(define-private (is-verified-operator (caller principal))
  (match (map-get? operators { operator: caller })
    op (get verified op)
    false
  )
)

(define-private (calc-fee (amount uint))
  (/ (* amount (var-get protocol-fee-bps)) u10000)
)

(define-private (get-stake-weight (staker principal))
  (default-to u0
    (get amount (map-get? stakes { staker: staker })))
)

;; ---------------------------------------------------------------------------
;; Operator Management
;; ---------------------------------------------------------------------------

;; Register as an infrastructure operator
(define-public (register-operator (name (string-ascii 80)))
  (let ((caller tx-sender))
    (asserts! (is-none (map-get? operators { operator: caller })) ERR-ALREADY-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (map-set operators
      { operator: caller }
      {
        name:             name,
        registered-at:    stacks-block-height,
        verified:         false,
        total-projects:   u0,
        reputation-score: u500
      }
    )
    (ok true)
  )
)

;; Owner verifies an operator
(define-public (verify-operator (operator principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? operators { operator: operator })
      op
        (begin
          (map-set operators { operator: operator }
            (merge op { verified: true }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner adjusts an operator reputation score (0-1000)
(define-public (set-reputation (operator principal) (score uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (<= score u1000) ERR-INVALID-PARAMS)
    (match (map-get? operators { operator: operator })
      op
        (begin
          (map-set operators { operator: operator }
            (merge op { reputation-score: score }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get operator info
(define-read-only (get-operator (operator principal))
  (map-get? operators { operator: operator })
)

;; ---------------------------------------------------------------------------
;; Project Lifecycle
;; ---------------------------------------------------------------------------

;; Create a new infrastructure project
(define-public (create-project
    (name           (string-ascii 80))
    (description    (string-ascii 256))
    (infra-type     uint)
    (region         (string-ascii 64))
    (total-capex    uint)
    (latency-target uint)
    (coverage-sqkm  uint))
  (let (
    (caller     tx-sender)
    (project-id (+ (var-get project-nonce) u1))
  )
    (asserts! (is-verified-operator caller) ERR-UNAUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> total-capex u0) ERR-INVALID-AMOUNT)
    (asserts! (and (>= infra-type INFRA-EDGE-COMPUTE)
                   (<= infra-type INFRA-NETWORK-SWITCH)) ERR-INVALID-PARAMS)
    (var-set project-nonce project-id)
    (map-set projects
      { project-id: project-id }
      {
        name:              name,
        description:       description,
        infra-type:        infra-type,
        region:            region,
        operator:          caller,
        total-capex:       total-capex,
        funded-amount:     u0,
        released-amount:   u0,
        status:            STATUS-PROPOSED,
        created-at:        stacks-block-height,
        updated-at:        stacks-block-height,
        latency-target-ms: latency-target,
        coverage-sqkm:     coverage-sqkm
      }
    )
    (map-set project-milestone-count { project-id: project-id } { count: u0 })
    (map-set project-report-count    { project-id: project-id } { count: u0 })
    ;; Increment operator project count
    (match (map-get? operators { operator: caller })
      op (map-set operators { operator: caller }
            (merge op { total-projects: (+ (get total-projects op) u1) }))
      false
    )
    (ok project-id)
  )
)

;; Owner activates a proposed project
(define-public (activate-project (project-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-PROPOSED) ERR-INVALID-STATUS)
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          (map-set projects { project-id: project-id }
            (merge proj {
              status:     STATUS-ACTIVE,
              updated-at: stacks-block-height
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner or operator can pause an active project
(define-public (pause-project (project-id uint))
  (begin
    (asserts! (or (is-owner) (is-project-operator project-id tx-sender)) ERR-UNAUTHORIZED)
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          (map-set projects { project-id: project-id }
            (merge proj {
              status:     STATUS-PAUSED,
              updated-at: stacks-block-height
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner or operator can resume a paused project
(define-public (resume-project (project-id uint))
  (begin
    (asserts! (or (is-owner) (is-project-operator project-id tx-sender)) ERR-UNAUTHORIZED)
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-PAUSED) ERR-INVALID-STATUS)
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          (map-set projects { project-id: project-id }
            (merge proj {
              status:     STATUS-ACTIVE,
              updated-at: stacks-block-height
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner marks a project as completed
(define-public (complete-project (project-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          (map-set projects { project-id: project-id }
            (merge proj {
              status:     STATUS-COMPLETED,
              updated-at: stacks-block-height
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner cancels a project and allows refunds
(define-public (cancel-project (project-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (let ((s (get-project-status project-id)))
      (asserts! (or (is-eq s STATUS-PROPOSED)
                    (is-eq s STATUS-ACTIVE)
                    (is-eq s STATUS-PAUSED)) ERR-INVALID-STATUS))
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          (map-set projects { project-id: project-id }
            (merge proj {
              status:     STATUS-CANCELLED,
              updated-at: stacks-block-height
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-project-count)
  (var-get project-nonce)
)

;; ---------------------------------------------------------------------------
;; Investment / Funding
;; ---------------------------------------------------------------------------

;; Invest STX into an active project
(define-public (invest (project-id uint) (amount uint))
  (let (
    (caller tx-sender)
    (fee    (calc-fee amount))
    (net    (- amount fee))
  )
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (match (map-get? projects { project-id: project-id })
      proj
        (begin
          ;; Transfer STX from investor to contract
          (try! (stx-transfer? amount caller (as-contract tx-sender)))
          ;; Credit protocol treasury fee
          (var-set treasury-balance (+ (var-get treasury-balance) fee))
          ;; Update project funded amount
          (map-set projects { project-id: project-id }
            (merge proj {
              funded-amount: (+ (get funded-amount proj) net),
              updated-at:    stacks-block-height
            }))
          ;; Update investor balance
          (let ((prev (default-to u0
                        (get amount
                          (map-get? investor-balances
                            { project-id: project-id, investor: caller })))))
            (map-set investor-balances
              { project-id: project-id, investor: caller }
              { amount: (+ prev net) }))
          (ok net))
      ERR-NOT-FOUND
    )
  )
)

;; Investor requests refund on a cancelled project
(define-public (refund (project-id uint))
  (let ((caller tx-sender))
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-eq (get-project-status project-id) STATUS-CANCELLED) ERR-INVALID-STATUS)
    (match (map-get? investor-balances { project-id: project-id, investor: caller })
      bal
        (let ((refund-amount (get amount bal)))
          (asserts! (> refund-amount u0) ERR-INVALID-AMOUNT)
          (map-set investor-balances
            { project-id: project-id, investor: caller }
            { amount: u0 })
          (match (map-get? projects { project-id: project-id })
            proj
              (map-set projects { project-id: project-id }
                (merge proj {
                  funded-amount: (- (get funded-amount proj) refund-amount),
                  updated-at:    stacks-block-height
                }))
            false
          )
          (as-contract
            (stx-transfer? refund-amount tx-sender caller)))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get investor balance for a project
(define-read-only (get-investment (project-id uint) (investor principal))
  (map-get? investor-balances { project-id: project-id, investor: investor })
)

;; ---------------------------------------------------------------------------
;; Milestones
;; ---------------------------------------------------------------------------

;; Operator adds a milestone to an active project
(define-public (add-milestone
    (project-id   uint)
    (title        (string-ascii 80))
    (description  (string-ascii 256))
    (release-bps  uint)
    (due-block    uint))
  (let (
    (caller       tx-sender)
    (milestone-id (+ (var-get milestone-nonce) u1))
  )
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-project-operator project-id caller) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get-project-status project-id) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (and (> release-bps u0) (<= release-bps u10000)) ERR-INVALID-PARAMS)
    (asserts! (> due-block stacks-block-height) ERR-INVALID-PARAMS)
    (var-set milestone-nonce milestone-id)
    (map-set milestones
      { milestone-id: milestone-id }
      {
        project-id:   project-id,
        title:        title,
        description:  description,
        release-bps:  release-bps,
        due-block:    due-block,
        status:       MILESTONE-PENDING,
        submitted-at: stacks-block-height,
        reviewed-at:  u0,
        reviewer:     caller
      }
    )
    (match (map-get? project-milestone-count { project-id: project-id })
      mc (map-set project-milestone-count { project-id: project-id }
            { count: (+ (get count mc) u1) })
      false
    )
    (ok milestone-id)
  )
)

;; Operator submits a milestone for review (must be at or past due-block)
(define-public (submit-milestone (milestone-id uint))
  (let ((caller tx-sender))
    (match (map-get? milestones { milestone-id: milestone-id })
      ms
        (begin
          (asserts! (is-project-operator (get project-id ms) caller) ERR-UNAUTHORIZED)
          (asserts! (is-eq (get status ms) MILESTONE-PENDING) ERR-INVALID-STATUS)
          (asserts! (>= stacks-block-height (get due-block ms)) ERR-MILESTONE-NOT-DUE)
          (map-set milestones { milestone-id: milestone-id }
            (merge ms { status: MILESTONE-IN-REVIEW }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Owner approves a milestone and releases funds to operator
(define-public (approve-milestone (milestone-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? milestones { milestone-id: milestone-id })
      ms
        (begin
          (asserts! (is-eq (get status ms) MILESTONE-IN-REVIEW) ERR-INVALID-STATUS)
          (let ((project-id (get project-id ms)))
            (match (map-get? projects { project-id: project-id })
              proj
                (let (
                  (release-amount
                    (/ (* (get total-capex proj) (get release-bps ms)) u10000))
                  (available  (- (get funded-amount proj) (get released-amount proj)))
                  (operator   (get operator proj))
                )
                  (let ((to-release (if (> release-amount available) available release-amount)))
                    (asserts! (> to-release u0) ERR-INSUFFICIENT-FUNDS)
                    ;; Update milestone status
                    (map-set milestones { milestone-id: milestone-id }
                      (merge ms {
                        status:      MILESTONE-APPROVED,
                        reviewed-at: stacks-block-height,
                        reviewer:    tx-sender
                      }))
                    ;; Update project released amount
                    (map-set projects { project-id: project-id }
                      (merge proj {
                        released-amount: (+ (get released-amount proj) to-release),
                        updated-at:      stacks-block-height
                      }))
                    ;; Transfer funds to operator
                    (as-contract
                      (stx-transfer? to-release tx-sender operator))))
              ERR-NOT-FOUND
            )))
      ERR-NOT-FOUND
    )
  )
)

;; Owner rejects a milestone
(define-public (reject-milestone (milestone-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? milestones { milestone-id: milestone-id })
      ms
        (begin
          (asserts! (is-eq (get status ms) MILESTONE-IN-REVIEW) ERR-INVALID-STATUS)
          (map-set milestones { milestone-id: milestone-id }
            (merge ms {
              status:      MILESTONE-REJECTED,
              reviewed-at: stacks-block-height,
              reviewer:    tx-sender
            }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get milestone details
(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-milestone-count)
  (var-get milestone-nonce)
)

(define-read-only (get-project-milestone-count (project-id uint))
  (map-get? project-milestone-count { project-id: project-id })
)

;; ---------------------------------------------------------------------------
;; Performance Reporting
;; ---------------------------------------------------------------------------

;; Operator submits a performance report for an active project
(define-public (submit-performance-report
    (project-id        uint)
    (actual-latency-ms uint)
    (uptime-bps        uint)
    (nodes-online      uint)
    (notes             (string-ascii 256)))
  (let (
    (caller tx-sender)
    (count  (default-to u0
              (get count
                (map-get? project-report-count { project-id: project-id }))))
  )
    (asserts! (project-exists project-id) ERR-NOT-FOUND)
    (asserts! (is-project-operator project-id caller) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get-project-status project-id) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (<= uptime-bps u10000) ERR-INVALID-PARAMS)
    (map-set performance-reports
      { project-id: project-id, report-index: count }
      {
        reported-at:       stacks-block-height,
        reporter:          caller,
        actual-latency-ms: actual-latency-ms,
        uptime-bps:        uptime-bps,
        nodes-online:      nodes-online,
        notes:             notes
      }
    )
    (map-set project-report-count
      { project-id: project-id }
      { count: (+ count u1) })
    (ok count)
  )
)

;; Read-only: get a specific performance report
(define-read-only (get-performance-report (project-id uint) (report-index uint))
  (map-get? performance-reports { project-id: project-id, report-index: report-index })
)

(define-read-only (get-report-count (project-id uint))
  (map-get? project-report-count { project-id: project-id })
)

;; Read-only: check if a project meets its latency target per latest report
(define-read-only (meets-latency-target (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj
      (let ((count (default-to u0
                     (get count
                       (map-get? project-report-count { project-id: project-id })))))
        (if (is-eq count u0)
          false
          (match (map-get? performance-reports
                   { project-id: project-id, report-index: (- count u1) })
            report
              (<= (get actual-latency-ms report) (get latency-target-ms proj))
            false
          )
        ))
    false
  )
)

;; ---------------------------------------------------------------------------
;; Governance - Staking
;; ---------------------------------------------------------------------------

;; Stake STX to earn governance voting weight
(define-public (stake (amount uint) (lock-blocks uint))
  (let ((caller tx-sender))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> lock-blocks u0) ERR-INVALID-PARAMS)
    (let ((prev (default-to
                  { amount: u0, staked-at: u0, lock-until: u0 }
                  (map-get? stakes { staker: caller }))))
      (try! (stx-transfer? amount caller (as-contract tx-sender)))
      (var-set total-staked (+ (var-get total-staked) amount))
      (map-set stakes { staker: caller }
        {
          amount:     (+ (get amount prev) amount),
          staked-at:  stacks-block-height,
          lock-until: (+ stacks-block-height lock-blocks)
        })
      (ok true))
  )
)

;; Unstake STX after lock period expires
(define-public (unstake (amount uint))
  (let ((caller tx-sender))
    (match (map-get? stakes { staker: caller })
      s
        (begin
          (asserts! (>= stacks-block-height (get lock-until s)) ERR-UNAUTHORIZED)
          (asserts! (<= amount (get amount s)) ERR-INSUFFICIENT-FUNDS)
          (asserts! (> amount u0) ERR-INVALID-AMOUNT)
          (map-set stakes { staker: caller }
            (merge s { amount: (- (get amount s) amount) }))
          (var-set total-staked (- (var-get total-staked) amount))
          (as-contract
            (stx-transfer? amount tx-sender caller)))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get stake details for an address
(define-read-only (get-stake (staker principal))
  (map-get? stakes { staker: staker })
)

(define-read-only (get-total-staked)
  (var-get total-staked)
)

;; ---------------------------------------------------------------------------
;; Governance - Proposals
;; ---------------------------------------------------------------------------

;; Create a governance proposal (stakers only)
(define-public (create-proposal
    (title           (string-ascii 80))
    (description     (string-ascii 256))
    (action-type     (string-ascii 32))
    (param-uint      uint)
    (param-principal (optional principal)))
  (let (
    (caller      tx-sender)
    (proposal-id (+ (var-get proposal-nonce) u1))
    (weight      (get-stake-weight caller))
  )
    (asserts! (> weight u0) ERR-UNAUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (var-set proposal-nonce proposal-id)
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer:        caller,
        title:           title,
        description:     description,
        action-type:     action-type,
        param-uint:      param-uint,
        param-principal: param-principal,
        votes-for:       u0,
        votes-against:   u0,
        created-at:      stacks-block-height,
        ends-at:         (+ stacks-block-height PROPOSAL-VOTING-PERIOD),
        executed:        false
      }
    )
    (ok proposal-id)
  )
)

;; Cast a vote on an active proposal
(define-public (cast-vote (proposal-id uint) (support bool))
  (let (
    (caller tx-sender)
    (weight (get-stake-weight caller))
  )
    (asserts! (> weight u0) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller }))
              ERR-ALREADY-VOTED)
    (match (map-get? proposals { proposal-id: proposal-id })
      prop
        (begin
          (asserts! (< stacks-block-height (get ends-at prop)) ERR-VOTING-CLOSED)
          (map-set votes
            { proposal-id: proposal-id, voter: caller }
            { support: support, weight: weight })
          (map-set proposals { proposal-id: proposal-id }
            (merge prop
              (if support
                { votes-for:     (+ (get votes-for prop) weight),
                  votes-against: (get votes-against prop) }
                { votes-for:     (get votes-for prop),
                  votes-against: (+ (get votes-against prop) weight) })))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Execute a passed proposal (owner only, after voting period ends)
(define-public (execute-proposal (proposal-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? proposals { proposal-id: proposal-id })
      prop
        (begin
          (asserts! (>= stacks-block-height (get ends-at prop)) ERR-VOTING-CLOSED)
          (asserts! (not (get executed prop)) ERR-INVALID-STATUS)
          ;; Check quorum: votes-for must exceed PROPOSAL-QUORUM% of total stake
          (asserts!
            (>= (* (get votes-for prop) u100)
                (* (var-get total-staked) PROPOSAL-QUORUM))
            ERR-INVALID-PARAMS)
          (asserts! (> (get votes-for prop) (get votes-against prop)) ERR-INVALID-PARAMS)
          ;; Apply supported action: update protocol fee
          (if (is-eq (get action-type prop) "set-fee-bps")
            (var-set protocol-fee-bps (get param-uint prop))
            false
          )
          (map-set proposals { proposal-id: proposal-id }
            (merge prop { executed: true }))
          (ok true))
      ERR-NOT-FOUND
    )
  )
)

;; Read-only: get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-proposal-count)
  (var-get proposal-nonce)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; ---------------------------------------------------------------------------
;; Protocol Administration
;; ---------------------------------------------------------------------------

;; Owner withdraws accumulated protocol fees to a recipient address
(define-public (withdraw-fees (recipient principal) (amount uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (as-contract
      (stx-transfer? amount tx-sender recipient))
  )
)

;; Read-only: get current protocol fee in basis points
(define-read-only (get-protocol-fee-bps)
  (var-get protocol-fee-bps)
)

;; Read-only: get treasury balance
(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

;; ---------------------------------------------------------------------------
;; Analytics / Dashboard Helpers
;; ---------------------------------------------------------------------------

;; Read-only: summarize project funding status
(define-read-only (get-project-funding-summary (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj
      (some {
        total-capex:      (get total-capex proj),
        funded-amount:    (get funded-amount proj),
        released-amount:  (get released-amount proj),
        remaining-locked: (- (get funded-amount proj) (get released-amount proj)),
        pct-funded-bps:   (if (> (get total-capex proj) u0)
                            (/ (* (get funded-amount proj) u10000)
                               (get total-capex proj))
                            u0),
        pct-released-bps: (if (> (get total-capex proj) u0)
                            (/ (* (get released-amount proj) u10000)
                               (get total-capex proj))
                            u0)
      })
    none
  )
)

;; Read-only: latency performance vs target for the latest report
;; Returns target-ms, actual-ms, on-target flag, and uptime in basis points
(define-read-only (get-latency-performance (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj
      (let ((count (default-to u0
                     (get count
                       (map-get? project-report-count { project-id: project-id })))))
        (if (is-eq count u0)
          none
          (match (map-get? performance-reports
                   { project-id: project-id, report-index: (- count u1) })
            report
              (some {
                target-ms:  (get latency-target-ms proj),
                actual-ms:  (get actual-latency-ms report),
                on-target:  (<= (get actual-latency-ms report)
                                (get latency-target-ms proj)),
                uptime-bps: (get uptime-bps report),
                nodes-online: (get nodes-online report)
              })
            none
          )
        ))
    none
  )
)
