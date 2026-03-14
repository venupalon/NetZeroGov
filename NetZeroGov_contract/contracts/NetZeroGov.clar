;; NetZeroGov.clar
;; Orchestrates community consensus on carbon budgets, green-energy transition
;; milestones, and offset strategies on the Stacks blockchain.

;; ---------------------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-MEMBER        (err u101))
(define-constant ERR-NOT-MEMBER            (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u103))
(define-constant ERR-PROPOSAL-NOT-ACTIVE   (err u105))
(define-constant ERR-ALREADY-VOTED         (err u106))
(define-constant ERR-VOTING-CLOSED         (err u107))
(define-constant ERR-VOTING-OPEN           (err u108))
(define-constant ERR-INVALID-TYPE          (err u109))
(define-constant ERR-INVALID-VALUE         (err u110))
(define-constant ERR-MILESTONE-NOT-FOUND   (err u111))
(define-constant ERR-OFFSET-NOT-FOUND      (err u112))
(define-constant ERR-ALREADY-FINALIZED     (err u113))
(define-constant ERR-BUDGET-NOT-FOUND      (err u115))

;; Proposal types
(define-constant PROPOSAL-TYPE-BUDGET     u1)
(define-constant PROPOSAL-TYPE-MILESTONE  u2)
(define-constant PROPOSAL-TYPE-OFFSET     u3)
(define-constant PROPOSAL-TYPE-PARAM      u4)

;; Proposal statuses
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-PASSED    u2)
(define-constant STATUS-REJECTED  u3)
(define-constant STATUS-EXECUTED  u4)
(define-constant STATUS-CANCELED  u5)

;; Voting options
(define-constant VOTE-YES      u1)
(define-constant VOTE-NO       u2)
(define-constant VOTE-ABSTAIN  u3)

;; Default governance parameters (can be updated via PROPOSAL-TYPE-PARAM)
(define-constant DEFAULT-VOTING-PERIOD  u1440)     ;; ~10 days in blocks
(define-constant DEFAULT-QUORUM-PCT     u20)        ;; 20% of members must vote
(define-constant DEFAULT-APPROVAL-PCT   u51)        ;; simple majority
(define-constant DEFAULT-MIN-STAKE      u1000000)   ;; 1 STX in uSTX

;; ---------------------------------------------------------------------------
;; Data Variables
;; ---------------------------------------------------------------------------

(define-data-var proposal-nonce   uint u0)
(define-data-var milestone-nonce  uint u0)
(define-data-var offset-nonce     uint u0)
(define-data-var budget-nonce     uint u0)
(define-data-var member-count     uint u0)

;; Governance parameters (modifiable via governance proposals)
(define-data-var voting-period    uint DEFAULT-VOTING-PERIOD)
(define-data-var quorum-pct       uint DEFAULT-QUORUM-PCT)
(define-data-var approval-pct     uint DEFAULT-APPROVAL-PCT)
(define-data-var min-stake        uint DEFAULT-MIN-STAKE)
(define-data-var treasury-balance uint u0)

;; ---------------------------------------------------------------------------
;; Data Maps
;; ---------------------------------------------------------------------------

;; --- Members ---
(define-map members
  { address: principal }
  {
    joined-at:   uint,   ;; block height when joined
    stake:       uint,   ;; uSTX staked for voting weight
    vote-count:  uint,   ;; total votes cast
    is-active:   bool
  }
)

;; --- Carbon Budget Records ---
(define-map carbon-budgets
  { budget-id: uint }
  {
    title:        (string-ascii 64),
    description:  (string-ascii 256),
    year:         uint,   ;; target calendar year
    co2-limit-kg: uint,   ;; CO2 limit in kilograms
    proposed-by:  principal,
    enacted-at:   uint,   ;; block height when enacted
    is-active:    bool
  }
)

(define-map active-budget-by-year
  { year: uint }
  { budget-id: uint }
)

;; --- Green-Energy Transition Milestones ---
(define-map milestones
  { milestone-id: uint }
  {
    title:        (string-ascii 64),
    description:  (string-ascii 256),
    target-pct:   uint,          ;; target renewable energy percentage (0-100)
    target-block: uint,          ;; deadline block height
    proposed-by:  principal,
    enacted-at:   uint,
    achieved-at:  uint,          ;; 0 if not yet achieved
    evidence-uri: (string-ascii 128),
    is-achieved:  bool,
    is-active:    bool
  }
)

;; --- Carbon Offset Strategies ---
(define-map offset-strategies
  { offset-id: uint }
  {
    title:         (string-ascii 64),
    description:   (string-ascii 256),
    offset-type:   (string-ascii 64),  ;; e.g. "reforestation", "direct-air-capture"
    co2-target-kg: uint,               ;; CO2 offset target in kilograms
    cost-per-kg:   uint,               ;; cost in uSTX per kilogram
    proposed-by:   principal,
    enacted-at:    uint,
    verified-kg:   uint,               ;; cumulative verified offset
    is-active:     bool
  }
)

;; --- Proposals ---
(define-map proposals
  { proposal-id: uint }
  {
    proposal-type:   uint,              ;; PROPOSAL-TYPE-*
    title:           (string-ascii 64),
    description:     (string-ascii 256),
    proposed-by:     principal,
    created-at:      uint,              ;; block height of creation
    voting-ends-at:  uint,              ;; block height voting closes
    status:          uint,              ;; STATUS-*
    yes-votes:       uint,
    no-votes:        uint,
    abstain-votes:   uint,
    total-voters:    uint,
    ;; Payload fields - interpreted based on proposal-type
    payload-id:      uint,              ;; related record id (0 if creating new)
    payload-value-a: uint,              ;; multipurpose numeric payload
    payload-value-b: uint,              ;; multipurpose numeric payload
    payload-str-a:   (string-ascii 64),
    payload-str-b:   (string-ascii 256)
  }
)

;; --- Vote Records ---
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote:     uint,   ;; VOTE-YES / VOTE-NO / VOTE-ABSTAIN
    weight:   uint,   ;; voting weight (stake at time of vote)
    cast-at:  uint    ;; block height
  }
)

;; --- Offset Verifications ---
(define-map offset-verifications
  { offset-id: uint, verifier: principal }
  {
    verified-kg:  uint,
    evidence-uri: (string-ascii 128),
    verified-at:  uint
  }
)

;; ---------------------------------------------------------------------------
;; Private Helpers
;; ---------------------------------------------------------------------------

(define-private (is-member (addr principal))
  (match (map-get? members { address: addr })
    m (get is-active m)
    false
  )
)

(define-private (get-stake (addr principal))
  (match (map-get? members { address: addr })
    m (get stake m)
    u0
  )
)

(define-private (pct-of (value uint) (pct uint))
  (/ (* value pct) u100)
)

;; Simple majority: yes > no (abstain does not count)
(define-private (simple-majority (yes-votes uint) (no-votes uint))
  (> yes-votes no-votes)
)

(define-private (quorum-reached (total-voters uint))
  (let (
    (required (pct-of (var-get member-count) (var-get quorum-pct)))
  )
    (>= total-voters (if (is-eq required u0) u1 required))
  )
)

(define-private (next-proposal-id)
  (let ((nonce (+ (var-get proposal-nonce) u1)))
    (var-set proposal-nonce nonce)
    nonce
  )
)

(define-private (next-milestone-id)
  (let ((nonce (+ (var-get milestone-nonce) u1)))
    (var-set milestone-nonce nonce)
    nonce
  )
)

(define-private (next-offset-id)
  (let ((nonce (+ (var-get offset-nonce) u1)))
    (var-set offset-nonce nonce)
    nonce
  )
)

(define-private (next-budget-id)
  (let ((nonce (+ (var-get budget-nonce) u1)))
    (var-set budget-nonce nonce)
    nonce
  )
)

;; ---------------------------------------------------------------------------
;; Member Management
;; ---------------------------------------------------------------------------

;; Join the DAO by staking the minimum required STX
(define-public (join-dao)
  (let (
    (caller        tx-sender)
    (stake-amount  (var-get min-stake))
  )
    (asserts! (not (is-member caller)) ERR-ALREADY-MEMBER)
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    (map-set members
      { address: caller }
      {
        joined-at:  stacks-block-height,
        stake:      stake-amount,
        vote-count: u0,
        is-active:  true
      }
    )
    (var-set member-count     (+ (var-get member-count) u1))
    (var-set treasury-balance (+ (var-get treasury-balance) stake-amount))
    (ok stake-amount)
  )
)

;; Increase stake to boost voting weight
(define-public (increase-stake (additional uint))
  (let ((caller tx-sender))
    (asserts! (is-member caller) ERR-NOT-MEMBER)
    (asserts! (> additional u0) ERR-INVALID-VALUE)
    (try! (stx-transfer? additional caller (as-contract tx-sender)))
    (let ((m (unwrap! (map-get? members { address: caller }) ERR-NOT-MEMBER)))
      (map-set members
        { address: caller }
        (merge m { stake: (+ (get stake m) additional) })
      )
    )
    (var-set treasury-balance (+ (var-get treasury-balance) additional))
    (ok additional)
  )
)

;; Leave the DAO and reclaim staked STX
(define-public (leave-dao)
  (let (
    (caller tx-sender)
    (m      (unwrap! (map-get? members { address: caller }) ERR-NOT-MEMBER))
  )
    (asserts! (get is-active m) ERR-NOT-MEMBER)
    (let ((refund (get stake m)))
      (map-set members
        { address: caller }
        (merge m { is-active: false, stake: u0 })
      )
      (var-set member-count     (- (var-get member-count) u1))
      (var-set treasury-balance (- (var-get treasury-balance) refund))
      (try! (as-contract (stx-transfer? refund tx-sender caller)))
      (ok refund)
    )
  )
)

;; ---------------------------------------------------------------------------
;; Proposal Creation
;; ---------------------------------------------------------------------------

(define-private (create-proposal-internal
    (proposal-type   uint)
    (title           (string-ascii 64))
    (description     (string-ascii 256))
    (payload-id      uint)
    (payload-value-a uint)
    (payload-value-b uint)
    (payload-str-a   (string-ascii 64))
    (payload-str-b   (string-ascii 256))
  )
  (let (
    (caller   tx-sender)
    (pid      (next-proposal-id))
    (ends-at  (+ stacks-block-height (var-get voting-period)))
  )
    (asserts! (is-member caller) ERR-NOT-MEMBER)
    (map-set proposals
      { proposal-id: pid }
      {
        proposal-type:   proposal-type,
        title:           title,
        description:     description,
        proposed-by:     caller,
        created-at:      stacks-block-height,
        voting-ends-at:  ends-at,
        status:          STATUS-ACTIVE,
        yes-votes:       u0,
        no-votes:        u0,
        abstain-votes:   u0,
        total-voters:    u0,
        payload-id:      payload-id,
        payload-value-a: payload-value-a,
        payload-value-b: payload-value-b,
        payload-str-a:   payload-str-a,
        payload-str-b:   payload-str-b
      }
    )
    (ok pid)
  )
)

;; Propose a new carbon budget
;; payload-value-a = target year  |  payload-value-b = CO2 limit in kg
(define-public (propose-carbon-budget
    (title        (string-ascii 64))
    (description  (string-ascii 256))
    (year         uint)
    (co2-limit-kg uint)
  )
  (begin
    (asserts! (> year u0)         ERR-INVALID-VALUE)
    (asserts! (> co2-limit-kg u0) ERR-INVALID-VALUE)
    (create-proposal-internal
      PROPOSAL-TYPE-BUDGET title description u0 year co2-limit-kg "" "")
  )
)

;; Propose a green-energy transition milestone
;; payload-value-a = target renewable pct (0-100)
;; payload-value-b = blocks until deadline (from execution)
(define-public (propose-milestone
    (title           (string-ascii 64))
    (description     (string-ascii 256))
    (target-pct      uint)
    (deadline-blocks uint)
  )
  (begin
    (asserts! (<= target-pct u100)    ERR-INVALID-VALUE)
    (asserts! (> deadline-blocks u0)  ERR-INVALID-VALUE)
    (create-proposal-internal
      PROPOSAL-TYPE-MILESTONE title description u0 target-pct deadline-blocks "" "")
  )
)

;; Propose a carbon offset strategy
;; payload-value-a = CO2 target kg  |  payload-value-b = cost per kg (uSTX)
;; payload-str-a   = offset type label (e.g. "reforestation")
(define-public (propose-offset-strategy
    (title        (string-ascii 64))
    (description  (string-ascii 256))
    (offset-type  (string-ascii 32))
    (co2-target-kg uint)
    (cost-per-kg  uint)
  )
  (begin
    (asserts! (> co2-target-kg u0) ERR-INVALID-VALUE)
    (create-proposal-internal
      PROPOSAL-TYPE-OFFSET title description u0 co2-target-kg cost-per-kg offset-type "")
  )
)

;; Propose a governance parameter update
;; payload-str-a   = parameter name (see execute-param-proposal for valid names)
;; payload-value-a = new value
(define-public (propose-param-update
    (title       (string-ascii 64))
    (description (string-ascii 256))
    (param-name  (string-ascii 64))
    (new-value   uint)
  )
  (begin
    (asserts! (> new-value u0) ERR-INVALID-VALUE)
    (create-proposal-internal
      PROPOSAL-TYPE-PARAM title description u0 new-value u0 param-name "")
  )
)

;; ---------------------------------------------------------------------------
;; Voting
;; ---------------------------------------------------------------------------

(define-public (cast-vote (proposal-id uint) (vote uint))
  (let (
    (caller tx-sender)
    (p      (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-member caller)                          ERR-NOT-MEMBER)
    (asserts! (is-eq (get status p) STATUS-ACTIVE)        ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (<= stacks-block-height (get voting-ends-at p)) ERR-VOTING-CLOSED)
    (asserts! (or (is-eq vote VOTE-YES)
                  (is-eq vote VOTE-NO)
                  (is-eq vote VOTE-ABSTAIN))              ERR-INVALID-VALUE)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller }))
              ERR-ALREADY-VOTED)
    (let (
      (weight      (get-stake caller))
      (new-yes     (if (is-eq vote VOTE-YES)
                     (+ (get yes-votes p) weight)
                     (get yes-votes p)))
      (new-no      (if (is-eq vote VOTE-NO)
                     (+ (get no-votes p) weight)
                     (get no-votes p)))
      (new-abstain (if (is-eq vote VOTE-ABSTAIN)
                     (+ (get abstain-votes p) weight)
                     (get abstain-votes p)))
    )
      (map-set votes
        { proposal-id: proposal-id, voter: caller }
        { vote: vote, weight: weight, cast-at: stacks-block-height }
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge p {
          yes-votes:    new-yes,
          no-votes:     new-no,
          abstain-votes: new-abstain,
          total-voters: (+ (get total-voters p) u1)
        })
      )
      (let ((m (unwrap! (map-get? members { address: caller }) ERR-NOT-MEMBER)))
        (map-set members
          { address: caller }
          (merge m { vote-count: (+ (get vote-count m) u1) })
        )
      )
      (ok true)
    )
  )
)

;; ---------------------------------------------------------------------------
;; Proposal Finalization
;; ---------------------------------------------------------------------------

;; Anyone may call this after the voting window closes to record the result
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-eq (get status p) STATUS-ACTIVE)             ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (> stacks-block-height (get voting-ends-at p))   ERR-VOTING-OPEN)
    (let (
      (voters     (get total-voters p))
      (yes-w      (get yes-votes p))
      (no-w       (get no-votes p))
      (passed     (and (quorum-reached voters) (simple-majority yes-w no-w)))
      (new-status (if passed STATUS-PASSED STATUS-REJECTED))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge p { status: new-status })
      )
      (ok new-status)
    )
  )
)

;; ---------------------------------------------------------------------------
;; Proposal Execution
;; ---------------------------------------------------------------------------

;; Execute a passed proposal - enacts the underlying on-chain action
(define-public (execute-proposal (proposal-id uint))
  (let (
    (p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-eq (get status p) STATUS-PASSED) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (is-member tx-sender)                ERR-NOT-MEMBER)
    (let ((ptype (get proposal-type p)))
      (try! (if (is-eq ptype PROPOSAL-TYPE-BUDGET)
        (execute-budget-proposal p)
        (if (is-eq ptype PROPOSAL-TYPE-MILESTONE)
          (execute-milestone-proposal p)
          (if (is-eq ptype PROPOSAL-TYPE-OFFSET)
            (execute-offset-proposal p)
            (if (is-eq ptype PROPOSAL-TYPE-PARAM)
              (execute-param-proposal p)
              ERR-INVALID-TYPE
            )
          )
        )
      ))
    )
    (map-set proposals
      { proposal-id: proposal-id }
      (merge p { status: STATUS-EXECUTED })
    )
    (ok true)
  )
)

;; --- Internal executors ---

(define-private (execute-budget-proposal
    (p {
      proposal-type: uint, title: (string-ascii 64), description: (string-ascii 256),
      proposed-by: principal, created-at: uint, voting-ends-at: uint, status: uint,
      yes-votes: uint, no-votes: uint, abstain-votes: uint, total-voters: uint,
      payload-id: uint, payload-value-a: uint, payload-value-b: uint,
      payload-str-a: (string-ascii 64), payload-str-b: (string-ascii 256)
    })
  )
  (let (
    (bid   (next-budget-id))
    (year  (get payload-value-a p))
    (limit (get payload-value-b p))
  )
    (map-set carbon-budgets
      { budget-id: bid }
      {
        title:        (get title p),
        description:  (get description p),
        year:         year,
        co2-limit-kg: limit,
        proposed-by:  (get proposed-by p),
        enacted-at:   stacks-block-height,
        is-active:    true
      }
    )
    (map-set active-budget-by-year { year: year } { budget-id: bid })
    (ok bid)
  )
)

(define-private (execute-milestone-proposal
    (p {
      proposal-type: uint, title: (string-ascii 64), description: (string-ascii 256),
      proposed-by: principal, created-at: uint, voting-ends-at: uint, status: uint,
      yes-votes: uint, no-votes: uint, abstain-votes: uint, total-voters: uint,
      payload-id: uint, payload-value-a: uint, payload-value-b: uint,
      payload-str-a: (string-ascii 64), payload-str-b: (string-ascii 256)
    })
  )
  (let (
    (mid           (next-milestone-id))
    (target-pct    (get payload-value-a p))
    (deadline-blks (get payload-value-b p))
    (target-block  (+ stacks-block-height deadline-blks))
  )
    (map-set milestones
      { milestone-id: mid }
      {
        title:        (get title p),
        description:  (get description p),
        target-pct:   target-pct,
        target-block: target-block,
        proposed-by:  (get proposed-by p),
        enacted-at:   stacks-block-height,
        achieved-at:  u0,
        evidence-uri: "",
        is-achieved:  false,
        is-active:    true
      }
    )
    (ok mid)
  )
)

(define-private (execute-offset-proposal
    (p {
      proposal-type: uint, title: (string-ascii 64), description: (string-ascii 256),
      proposed-by: principal, created-at: uint, voting-ends-at: uint, status: uint,
      yes-votes: uint, no-votes: uint, abstain-votes: uint, total-voters: uint,
      payload-id: uint, payload-value-a: uint, payload-value-b: uint,
      payload-str-a: (string-ascii 64), payload-str-b: (string-ascii 256)
    })
  )
  (let (
    (oid         (next-offset-id))
    (co2-target  (get payload-value-a p))
    (cost-per-kg (get payload-value-b p))
  )
    (map-set offset-strategies
      { offset-id: oid }
      {
        title:         (get title p),
        description:   (get description p),
        offset-type:   (get payload-str-a p),
        co2-target-kg: co2-target,
        cost-per-kg:   cost-per-kg,
        proposed-by:   (get proposed-by p),
        enacted-at:    stacks-block-height,
        verified-kg:   u0,
        is-active:     true
      }
    )
    (ok oid)
  )
)

;; Valid param-name values: "voting-period", "quorum-pct", "approval-pct", "min-stake"
(define-private (execute-param-proposal
    (p {
      proposal-type: uint, title: (string-ascii 64), description: (string-ascii 256),
      proposed-by: principal, created-at: uint, voting-ends-at: uint, status: uint,
      yes-votes: uint, no-votes: uint, abstain-votes: uint, total-voters: uint,
      payload-id: uint, payload-value-a: uint, payload-value-b: uint,
      payload-str-a: (string-ascii 64), payload-str-b: (string-ascii 256)
    })
  )
  (let (
    (param-name (get payload-str-a p))
    (new-value  (get payload-value-a p))
  )
    (if (is-eq param-name "voting-period")
      (begin (var-set voting-period new-value) (ok new-value))
      (if (is-eq param-name "quorum-pct")
        (begin
          (asserts! (<= new-value u100) ERR-INVALID-VALUE)
          (var-set quorum-pct new-value)
          (ok new-value)
        )
        (if (is-eq param-name "approval-pct")
          (begin
            (asserts! (<= new-value u100) ERR-INVALID-VALUE)
            (var-set approval-pct new-value)
            (ok new-value)
          )
          (if (is-eq param-name "min-stake")
            (begin (var-set min-stake new-value) (ok new-value))
            ERR-INVALID-TYPE
          )
        )
      )
    )
  )
)

;; ---------------------------------------------------------------------------
;; Milestone Achievement
;; ---------------------------------------------------------------------------

;; Any member can report that a milestone has been achieved with supporting evidence
(define-public (report-milestone-achieved
    (milestone-id uint)
    (evidence-uri (string-ascii 128))
  )
  (let (
    (caller tx-sender)
    (ms     (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
  )
    (asserts! (is-member caller)      ERR-NOT-MEMBER)
    (asserts! (get is-active ms)      ERR-MILESTONE-NOT-FOUND)
    (asserts! (not (get is-achieved ms)) ERR-ALREADY-FINALIZED)
    (map-set milestones
      { milestone-id: milestone-id }
      (merge ms {
        is-achieved:  true,
        achieved-at:  stacks-block-height,
        evidence-uri: evidence-uri
      })
    )
    (ok milestone-id)
  )
)

;; ---------------------------------------------------------------------------
;; Offset Strategy Verification
;; ---------------------------------------------------------------------------

;; Record a verified carbon offset amount against an active strategy.
;; Each member may submit one verification per strategy.
(define-public (record-offset-verification
    (offset-id    uint)
    (verified-kg  uint)
    (evidence-uri (string-ascii 128))
  )
  (let (
    (caller tx-sender)
    (os     (unwrap! (map-get? offset-strategies { offset-id: offset-id }) ERR-OFFSET-NOT-FOUND))
  )
    (asserts! (is-member caller)    ERR-NOT-MEMBER)
    (asserts! (get is-active os)    ERR-OFFSET-NOT-FOUND)
    (asserts! (> verified-kg u0)    ERR-INVALID-VALUE)
    (asserts! (is-none (map-get? offset-verifications { offset-id: offset-id, verifier: caller }))
              ERR-ALREADY-VOTED)
    (map-set offset-verifications
      { offset-id: offset-id, verifier: caller }
      {
        verified-kg:  verified-kg,
        evidence-uri: evidence-uri,
        verified-at:  stacks-block-height
      }
    )
    (map-set offset-strategies
      { offset-id: offset-id }
      (merge os { verified-kg: (+ (get verified-kg os) verified-kg) })
    )
    (ok verified-kg)
  )
)

;; ---------------------------------------------------------------------------
;; Admin / Emergency Functions (owner only)
;; ---------------------------------------------------------------------------

;; Cancel an active proposal before voting closes
(define-public (cancel-proposal (proposal-id uint))
  (let (
    (p (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-ALREADY-FINALIZED)
    (map-set proposals
      { proposal-id: proposal-id }
      (merge p { status: STATUS-CANCELED })
    )
    (ok true)
  )
)

(define-public (deactivate-budget (budget-id uint))
  (let (
    (b (unwrap! (map-get? carbon-budgets { budget-id: budget-id }) ERR-BUDGET-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set carbon-budgets { budget-id: budget-id } (merge b { is-active: false }))
    (ok true)
  )
)

(define-public (deactivate-milestone (milestone-id uint))
  (let (
    (ms (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set milestones { milestone-id: milestone-id } (merge ms { is-active: false }))
    (ok true)
  )
)

(define-public (deactivate-offset (offset-id uint))
  (let (
    (os (unwrap! (map-get? offset-strategies { offset-id: offset-id }) ERR-OFFSET-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set offset-strategies { offset-id: offset-id } (merge os { is-active: false }))
    (ok true)
  )
)

;; ---------------------------------------------------------------------------
;; Read-Only Queries
;; ---------------------------------------------------------------------------

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-member-info (addr principal))
  (map-get? members { address: addr })
)

(define-read-only (get-carbon-budget (budget-id uint))
  (map-get? carbon-budgets { budget-id: budget-id })
)

(define-read-only (get-budget-for-year (year uint))
  (match (map-get? active-budget-by-year { year: year })
    bref (map-get? carbon-budgets { budget-id: (get budget-id bref) })
    none
  )
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-offset-strategy (offset-id uint))
  (map-get? offset-strategies { offset-id: offset-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-offset-verification (offset-id uint) (verifier principal))
  (map-get? offset-verifications { offset-id: offset-id, verifier: verifier })
)

(define-read-only (get-governance-params)
  {
    voting-period:    (var-get voting-period),
    quorum-pct:       (var-get quorum-pct),
    approval-pct:     (var-get approval-pct),
    min-stake:        (var-get min-stake),
    member-count:     (var-get member-count),
    treasury-balance: (var-get treasury-balance),
    proposal-count:   (var-get proposal-nonce),
    milestone-count:  (var-get milestone-nonce),
    offset-count:     (var-get offset-nonce),
    budget-count:     (var-get budget-nonce)
  }
)

(define-read-only (is-dao-member (addr principal))
  (is-member addr)
)

(define-read-only (get-proposal-result (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p {
      status:        (get status p),
      yes-votes:     (get yes-votes p),
      no-votes:      (get no-votes p),
      abstain-votes: (get abstain-votes p),
      total-voters:  (get total-voters p),
      quorum-met:    (quorum-reached (get total-voters p)),
      passed:        (simple-majority (get yes-votes p) (get no-votes p))
    }
    {
      status: u0, yes-votes: u0, no-votes: u0,
      abstain-votes: u0, total-voters: u0,
      quorum-met: false, passed: false
    }
  )
)

(define-read-only (get-milestone-status (milestone-id uint))
  (match (map-get? milestones { milestone-id: milestone-id })
    ms {
      is-active:    (get is-active ms),
      is-achieved:  (get is-achieved ms),
      target-pct:   (get target-pct ms),
      target-block: (get target-block ms),
      achieved-at:  (get achieved-at ms),
      evidence-uri: (get evidence-uri ms),
      overdue:      (and
                      (not (get is-achieved ms))
                      (> stacks-block-height (get target-block ms)))
    }
    {
      is-active: false, is-achieved: false,
      target-pct: u0, target-block: u0, achieved-at: u0,
      evidence-uri: "", overdue: false
    }
  )
)

(define-read-only (get-offset-progress (offset-id uint))
  (match (map-get? offset-strategies { offset-id: offset-id })
    os {
      co2-target-kg: (get co2-target-kg os),
      verified-kg:   (get verified-kg os),
      remaining-kg:  (if (>= (get verified-kg os) (get co2-target-kg os))
                       u0
                       (- (get co2-target-kg os) (get verified-kg os))),
      pct-complete:  (if (is-eq (get co2-target-kg os) u0)
                       u0
                       (/ (* (get verified-kg os) u100) (get co2-target-kg os))),
      is-active:     (get is-active os)
    }
    {
      co2-target-kg: u0, verified-kg: u0,
      remaining-kg: u0, pct-complete: u0, is-active: false
    }
  )
)
