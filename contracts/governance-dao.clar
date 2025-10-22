;; governance-dao.clar
;; Manages issuer onboarding, schema versions, default expiries, and fee policies
;; Via proposals and voting mechanism

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u500))
(define-constant err-proposal-not-found (err u501))
(define-constant err-proposal-expired (err u502))
(define-constant err-proposal-executed (err u503))
(define-constant err-already-voted (err u504))
(define-constant err-invalid-proposal (err u505))
(define-constant err-quorum-not-met (err u506))
(define-constant err-threshold-not-met (err u507))

;; Proposal types
(define-constant proposal-type-add-issuer "add-issuer")
(define-constant proposal-type-remove-issuer "remove-issuer")
(define-constant proposal-type-update-schema "update-schema")
(define-constant proposal-type-set-expiry "set-expiry")
(define-constant proposal-type-update-fees "update-fees")
(define-constant proposal-type-parameter "parameter")

;; Governance parameters
(define-data-var proposal-id-nonce uint u0)
(define-data-var voting-period uint u1440) ;; ~10 days in blocks (144 blocks/day)
(define-data-var execution-delay uint u144)  ;; ~1 day delay
(define-data-var quorum-threshold uint u30)  ;; 30% of total voting power
(define-data-var approval-threshold uint u51) ;; 51% of votes cast
(define-data-var min-voting-power uint u100)

;; Data Maps
(define-map proposals
  uint
  {
    proposer: principal,
    proposal-type: (string-ascii 32),
    title: (string-ascii 128),
    description: (string-ascii 512),
    target: (optional principal),
    parameter-name: (optional (string-ascii 64)),
    parameter-value: (optional uint),
    start-block: uint,
    end-block: uint,
    executed: bool,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,  ;; true = for, false = against
    voting-power: uint,
    timestamp: uint
  }
)

(define-map voting-power
  principal
  uint
)

(define-map governance-members
  principal
  {
    joined-at: uint,
    total-votes-cast: uint,
    proposals-created: uint,
    is-active: bool
  }
)

;; Schema version tracking
(define-map schema-versions
  uint
  {
    version: (string-ascii 32),
    description: (string-ascii 256),
    active: bool,
    updated-at: uint
  }
)

(define-data-var current-schema-version uint u1)

;; Default expiry policies by skill family
(define-map default-expiries
  (string-ascii 64)  ;; skill family
  {
    expiry-blocks: uint,
    renewable: bool,
    updated-at: uint
  }
)

;; Fee structure
(define-map fee-schedule
  (string-ascii 32)  ;; operation type
  {
    fee-amount: uint,
    updated-at: uint
  }
)

;; Initialize contract owner with voting power
(map-set voting-power contract-owner u1000)
(map-set governance-members contract-owner {
  joined-at: u0,
  total-votes-cast: u0,
  proposals-created: u0,
  is-active: true
})

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals proposal-id))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-voting-power (member principal))
  (ok (default-to u0 (map-get? voting-power member)))
)

(define-read-only (get-governance-member (member principal))
  (ok (map-get? governance-members member))
)

(define-read-only (get-governance-parameters)
  (ok {
    voting-period: (var-get voting-period),
    execution-delay: (var-get execution-delay),
    quorum-threshold: (var-get quorum-threshold),
    approval-threshold: (var-get approval-threshold),
    min-voting-power: (var-get min-voting-power)
  })
)

(define-read-only (get-schema-version (version-id uint))
  (ok (map-get? schema-versions version-id))
)

(define-read-only (get-current-schema-version)
  (ok (var-get current-schema-version))
)

(define-read-only (get-default-expiry (skill-family (string-ascii 64)))
  (ok (map-get? default-expiries skill-family))
)

(define-read-only (get-fee (operation-type (string-ascii 32)))
  (ok (map-get? fee-schedule operation-type))
)

(define-read-only (can-execute (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (ok (and
        (>= stacks-block-height (+ (get end-block proposal) (var-get execution-delay)))
        (not (get executed proposal))
        (>= (get votes-for proposal) 
            (* (get total-votes proposal) (var-get approval-threshold) (/ u1 u100)))
        (>= (get total-votes proposal)
            (* (var-get quorum-threshold) (/ u1 u100)))
      ))
    (err err-proposal-not-found)
  )
)

(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let (
        (is-active (and
          (>= stacks-block-height (get start-block proposal))
          (< stacks-block-height (get end-block proposal))
        ))
        (votes-needed (* (get total-votes proposal) (var-get approval-threshold) (/ u1 u100)))
        (quorum-needed (* (var-get quorum-threshold) (/ u1 u100)))
      )
        (ok {
          proposal-id: proposal-id,
          is-active: is-active,
          is-passed: (>= (get votes-for proposal) votes-needed),
          is-executed: (get executed proposal),
          votes-for: (get votes-for proposal),
          votes-against: (get votes-against proposal),
          total-votes: (get total-votes proposal),
          quorum-met: (>= (get total-votes proposal) quorum-needed)
        })
      )
    (err err-proposal-not-found)
  )
)

;; Public write functions
(define-public (create-proposal
  (proposal-type (string-ascii 32))
  (title (string-ascii 128))
  (description (string-ascii 512))
  (target (optional principal))
  (parameter-name (optional (string-ascii 64)))
  (parameter-value (optional uint))
)
  (let (
    (proposal-id (+ (var-get proposal-id-nonce) u1))
    (member-power (default-to u0 (map-get? voting-power tx-sender)))
  )
    ;; Check voting power
    (asserts! (>= member-power (var-get min-voting-power)) err-not-authorized)
    
    ;; Create proposal
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: proposal-type,
      title: title,
      description: description,
      target: target,
      parameter-name: parameter-name,
      parameter-value: parameter-value,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height (var-get voting-period)),
      executed: false,
      votes-for: u0,
      votes-against: u0,
      total-votes: u0
    })
    
    ;; Update member stats
    (match (map-get? governance-members tx-sender)
      member-data
        (map-set governance-members tx-sender
          (merge member-data { proposals-created: (+ (get proposals-created member-data) u1) })
        )
      (map-set governance-members tx-sender {
        joined-at: stacks-block-height,
        total-votes-cast: u0,
        proposals-created: u1,
        is-active: true
      })
    )
    
    ;; Increment nonce
    (var-set proposal-id-nonce proposal-id)
    
    ;; Print event
    (print {
      event: "proposal-created",
      proposal-id: proposal-id,
      proposer: tx-sender,
      proposal-type: proposal-type,
      title: title
    })
    
    (ok proposal-id)
  )
)

(define-public (vote (proposal-id uint) (vote-for bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
    (voter-power (default-to u0 (map-get? voting-power tx-sender)))
  )
    ;; Check voting period is active
    (asserts! (>= stacks-block-height (get start-block proposal)) err-proposal-expired)
    (asserts! (< stacks-block-height (get end-block proposal)) err-proposal-expired)
    
    ;; Check hasn't voted already
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
      err-already-voted
    )
    
    ;; Check has voting power
    (asserts! (> voter-power u0) err-not-authorized)
    
    ;; Record vote
    (map-set proposal-votes { proposal-id: proposal-id, voter: tx-sender } {
      vote: vote-for,
      voting-power: voter-power,
      timestamp: stacks-block-height
    })
    
    ;; Update proposal vote counts
    (map-set proposals proposal-id
      (merge proposal {
        votes-for: (if vote-for (+ (get votes-for proposal) voter-power) (get votes-for proposal)),
        votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-power)),
        total-votes: (+ (get total-votes proposal) voter-power)
      })
    )
    
    ;; Update member stats
    (match (map-get? governance-members tx-sender)
      member-data
        (map-set governance-members tx-sender
          (merge member-data { total-votes-cast: (+ (get total-votes-cast member-data) u1) })
        )
      true
    )
    
    ;; Print event
    (print {
      event: "vote-cast",
      proposal-id: proposal-id,
      voter: tx-sender,
      vote-for: vote-for,
      voting-power: voter-power
    })
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
  )
    ;; Check voting period ended
    (asserts! (>= stacks-block-height (get end-block proposal)) err-proposal-expired)
    
    ;; Check execution delay passed
    (asserts! (>= stacks-block-height (+ (get end-block proposal) (var-get execution-delay)))
      err-proposal-expired
    )
    
    ;; Check not already executed
    (asserts! (not (get executed proposal)) err-proposal-executed)
    
    ;; Check quorum met
    (asserts! (>= (get total-votes proposal) (* (var-get quorum-threshold) (/ u1 u100)))
      err-quorum-not-met
    )
    
    ;; Check approval threshold met
    (asserts! (>= (get votes-for proposal)
                  (* (get total-votes proposal) (var-get approval-threshold) (/ u1 u100)))
      err-threshold-not-met
    )
    
    ;; Mark as executed
    (map-set proposals proposal-id (merge proposal { executed: true }))
    
    ;; Print event
    (print {
      event: "proposal-executed",
      proposal-id: proposal-id,
      executed-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (grant-voting-power (member principal) (power uint))
  (begin
    ;; Only existing members with high power can grant
    (asserts! (>= (default-to u0 (map-get? voting-power tx-sender)) u500) err-not-authorized)
    
    ;; Grant power
    (map-set voting-power member power)
    
    ;; Add to governance members if new
    (if (is-none (map-get? governance-members member))
      (map-set governance-members member {
        joined-at: stacks-block-height,
        total-votes-cast: u0,
        proposals-created: u0,
        is-active: true
      })
      true
    )
    
    ;; Print event
    (print {
      event: "voting-power-granted",
      member: member,
      power: power,
      granted-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (set-default-expiry
  (skill-family (string-ascii 64))
  (expiry-blocks uint)
  (renewable bool)
)
  (begin
    ;; Only high-power members can set
    (asserts! (>= (default-to u0 (map-get? voting-power tx-sender)) u500) err-not-authorized)
    
    (map-set default-expiries skill-family {
      expiry-blocks: expiry-blocks,
      renewable: renewable,
      updated-at: stacks-block-height
    })
    
    (print {
      event: "default-expiry-set",
      skill-family: skill-family,
      expiry-blocks: expiry-blocks
    })
    
    (ok true)
  )
)

(define-public (update-schema-version
  (version (string-ascii 32))
  (description (string-ascii 256))
)
  (let (
    (new-version-id (+ (var-get current-schema-version) u1))
  )
    ;; Only high-power members can update
    (asserts! (>= (default-to u0 (map-get? voting-power tx-sender)) u500) err-not-authorized)
    
    (map-set schema-versions new-version-id {
      version: version,
      description: description,
      active: true,
      updated-at: stacks-block-height
    })
    
    (var-set current-schema-version new-version-id)
    
    (print {
      event: "schema-version-updated",
      version-id: new-version-id,
      version: version
    })
    
    (ok new-version-id)
  )
)

(define-public (set-fee
  (operation-type (string-ascii 32))
  (fee-amount uint)
)
  (begin
    ;; Only high-power members can set fees
    (asserts! (>= (default-to u0 (map-get? voting-power tx-sender)) u500) err-not-authorized)
    
    (map-set fee-schedule operation-type {
      fee-amount: fee-amount,
      updated-at: stacks-block-height
    })
    
    (print {
      event: "fee-updated",
      operation-type: operation-type,
      fee-amount: fee-amount
    })
    
    (ok true)
  )
)

(define-public (update-governance-parameter (param-name (string-ascii 32)) (param-value uint))
  (begin
    ;; Only high-power members can update
    (asserts! (>= (default-to u0 (map-get? voting-power tx-sender)) u500) err-not-authorized)
    
    ;; Update based on param name (simplified for demonstration)
    (if (is-eq param-name "voting-period")
      (var-set voting-period param-value)
      (if (is-eq param-name "quorum-threshold")
        (var-set quorum-threshold param-value)
        (var-set approval-threshold param-value)
      )
    )
    
    (print {
      event: "governance-parameter-updated",
      param-name: param-name,
      param-value: param-value
    })
    
    (ok true)
  )
)

;; title: governance-dao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

