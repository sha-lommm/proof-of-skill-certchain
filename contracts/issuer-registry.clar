;; issuer-registry.clar
;; DAO-governed allowlist of authorized credential issuers
;; Manages roles, accreditation metadata, and enable/disable controls

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-issuer-not-found (err u202))
(define-constant err-issuer-exists (err u203))
(define-constant err-issuer-disabled (err u204))
(define-constant err-insufficient-stake (err u205))
(define-constant err-invalid-role (err u206))

;; Role constants
(define-constant role-issuer "issuer")
(define-constant role-auditor "auditor")
(define-constant role-regulator "regulator")
(define-constant role-admin "admin")

;; Data Variables
(define-data-var min-stake-amount uint u1000000) ;; 1 STX in micro-STX
(define-data-var total-issuers uint u0)

;; Data Maps
(define-map issuers
  principal
  {
    enabled: bool,
    role: (string-ascii 16),
    name-hash: (buff 32),
    accreditation-id: (string-ascii 64),
    jurisdiction: (string-ascii 32),
    website-hash: (buff 32),
    stake-amount: uint,
    registration-date: uint,
    last-updated: uint,
    certificates-issued: uint
  }
)

(define-map issuer-stakes
  principal
  uint
)

(define-map role-members
  (string-ascii 16)
  (list 100 principal)
)

(define-map admin-principals
  principal
  bool
)

;; Initialize contract owner as admin
(map-set admin-principals contract-owner true)

;; Authorization functions
(define-read-only (is-admin (account principal))
  (default-to false (map-get? admin-principals account))
)

(define-read-only (is-issuer-enabled (issuer principal))
  (match (map-get? issuers issuer)
    issuer-data (get enabled issuer-data)
    false
  )
)

(define-read-only (is-issuer-registered (issuer principal))
  (is-some (map-get? issuers issuer))
)

;; Read-only functions
(define-read-only (get-issuer (issuer principal))
  (ok (map-get? issuers issuer))
)

(define-read-only (get-issuer-stake (issuer principal))
  (ok (default-to u0 (map-get? issuer-stakes issuer)))
)

(define-read-only (get-role-members (role (string-ascii 16)))
  (ok (default-to (list) (map-get? role-members role)))
)

(define-read-only (get-min-stake-amount)
  (ok (var-get min-stake-amount))
)

(define-read-only (get-total-issuers)
  (ok (var-get total-issuers))
)

(define-read-only (get-issuer-certificate-count (issuer principal))
  (match (map-get? issuers issuer)
    issuer-data (ok (get certificates-issued issuer-data))
    (err err-issuer-not-found)
  )
)

;; Private functions
(define-private (add-to-role-list (role (string-ascii 16)) (issuer principal))
  (let (
    (current-list (default-to (list) (map-get? role-members role)))
  )
    (map-set role-members role (unwrap-panic (as-max-len? (append current-list issuer) u100)))
  )
)

(define-private (validate-role (role (string-ascii 16)))
  (or
    (is-eq role role-issuer)
    (or
      (is-eq role role-auditor)
      (or
        (is-eq role role-regulator)
        (is-eq role role-admin)
      )
    )
  )
)

;; Public functions
(define-public (register-issuer
  (issuer principal)
  (role (string-ascii 16))
  (name-hash (buff 32))
  (accreditation-id (string-ascii 64))
  (jurisdiction (string-ascii 32))
  (website-hash (buff 32))
)
  (begin
    ;; Only admins can register new issuers
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Check issuer doesn't already exist
    (asserts! (is-none (map-get? issuers issuer)) err-issuer-exists)
    
    ;; Validate role
    (asserts! (validate-role role) err-invalid-role)
    
    ;; Create issuer record
    (map-set issuers issuer {
      enabled: true,
      role: role,
      name-hash: name-hash,
      accreditation-id: accreditation-id,
      jurisdiction: jurisdiction,
      website-hash: website-hash,
      stake-amount: u0,
      registration-date: stacks-block-height,
      last-updated: stacks-block-height,
      certificates-issued: u0
    })
    
    ;; Add to role list
    (add-to-role-list role issuer)
    
    ;; Increment total issuers
    (var-set total-issuers (+ (var-get total-issuers) u1))
    
    ;; Print event
    (print {
      event: "issuer-registered",
      issuer: issuer,
      role: role,
      registered-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (update-issuer-info
  (issuer principal)
  (name-hash (buff 32))
  (accreditation-id (string-ascii 64))
  (jurisdiction (string-ascii 32))
  (website-hash (buff 32))
)
  (let (
    (issuer-data (unwrap! (map-get? issuers issuer) err-issuer-not-found))
  )
    ;; Only admins or the issuer themselves can update
    (asserts! (or (is-admin tx-sender) (is-eq tx-sender issuer)) err-not-authorized)
    
    ;; Update issuer record
    (map-set issuers issuer (merge issuer-data {
      name-hash: name-hash,
      accreditation-id: accreditation-id,
      jurisdiction: jurisdiction,
      website-hash: website-hash,
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "issuer-updated",
      issuer: issuer,
      updated-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (enable-issuer (issuer principal))
  (let (
    (issuer-data (unwrap! (map-get? issuers issuer) err-issuer-not-found))
  )
    ;; Only admins can enable
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Update enabled status
    (map-set issuers issuer (merge issuer-data {
      enabled: true,
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "issuer-enabled",
      issuer: issuer,
      enabled-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (disable-issuer (issuer principal) (reason (string-ascii 128)))
  (let (
    (issuer-data (unwrap! (map-get? issuers issuer) err-issuer-not-found))
  )
    ;; Only admins can disable
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Update enabled status
    (map-set issuers issuer (merge issuer-data {
      enabled: false,
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "issuer-disabled",
      issuer: issuer,
      reason: reason,
      disabled-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (stake-tokens (amount uint))
  (let (
    (issuer-data (unwrap! (map-get? issuers tx-sender) err-issuer-not-found))
    (current-stake (default-to u0 (map-get? issuer-stakes tx-sender)))
  )
    ;; Transfer STX to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update stake records
    (map-set issuer-stakes tx-sender (+ current-stake amount))
    (map-set issuers tx-sender (merge issuer-data {
      stake-amount: (+ current-stake amount),
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "stake-deposited",
      issuer: tx-sender,
      amount: amount,
      total-stake: (+ current-stake amount)
    })
    
    (ok true)
  )
)

(define-public (withdraw-stake (amount uint))
  (let (
    (issuer-data (unwrap! (map-get? issuers tx-sender) err-issuer-not-found))
    (current-stake (default-to u0 (map-get? issuer-stakes tx-sender)))
  )
    ;; Ensure sufficient stake
    (asserts! (>= current-stake amount) err-insufficient-stake)
    
    ;; Transfer STX back to issuer
    (try! (as-contract (stx-transfer? amount (as-contract tx-sender) tx-sender)))
    
    ;; Update stake records
    (map-set issuer-stakes tx-sender (- current-stake amount))
    (map-set issuers tx-sender (merge issuer-data {
      stake-amount: (- current-stake amount),
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "stake-withdrawn",
      issuer: tx-sender,
      amount: amount,
      remaining-stake: (- current-stake amount)
    })
    
    (ok true)
  )
)

(define-public (slash-stake (issuer principal) (amount uint) (reason (string-ascii 128)))
  (let (
    (issuer-data (unwrap! (map-get? issuers issuer) err-issuer-not-found))
    (current-stake (default-to u0 (map-get? issuer-stakes issuer)))
  )
    ;; Only admins can slash
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Ensure sufficient stake to slash
    (asserts! (>= current-stake amount) err-insufficient-stake)
    
    ;; Update stake records (slashed amount remains in contract)
    (map-set issuer-stakes issuer (- current-stake amount))
    (map-set issuers issuer (merge issuer-data {
      stake-amount: (- current-stake amount),
      last-updated: stacks-block-height
    }))
    
    ;; Print event
    (print {
      event: "stake-slashed",
      issuer: issuer,
      amount: amount,
      reason: reason,
      slashed-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (increment-certificate-count (issuer principal))
  (let (
    (issuer-data (unwrap! (map-get? issuers issuer) err-issuer-not-found))
  )
    ;; Update certificate count
    (map-set issuers issuer (merge issuer-data {
      certificates-issued: (+ (get certificates-issued issuer-data) u1),
      last-updated: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (add-admin (new-admin principal))
  (begin
    ;; Only existing admins can add new admins
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Add admin
    (map-set admin-principals new-admin true)
    
    ;; Print event
    (print {
      event: "admin-added",
      new-admin: new-admin,
      added-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (remove-admin (admin-to-remove principal))
  (begin
    ;; Only existing admins can remove admins
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Cannot remove self
    (asserts! (not (is-eq tx-sender admin-to-remove)) err-not-authorized)
    
    ;; Remove admin
    (map-delete admin-principals admin-to-remove)
    
    ;; Print event
    (print {
      event: "admin-removed",
      removed-admin: admin-to-remove,
      removed-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (update-min-stake (new-min-stake uint))
  (begin
    ;; Only admins can update
    (asserts! (is-admin tx-sender) err-not-authorized)
    
    ;; Update minimum stake
    (var-set min-stake-amount new-min-stake)
    
    ;; Print event
    (print {
      event: "min-stake-updated",
      new-min-stake: new-min-stake,
      updated-by: tx-sender
    })
    
    (ok true)
  )
)

;; title: issuer-registry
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

