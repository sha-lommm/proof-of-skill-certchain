;; skill-certificate.clar
;; Non-transferable NFT certificates for skill verification
;; Supports minting, revocation, and renewal with lineage tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-token-not-found (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-issuer (err u105))
(define-constant err-expired (err u106))

;; Status constants
(define-constant status-valid "valid")
(define-constant status-revoked "revoked")
(define-constant status-expired "expired")
(define-constant status-superseded "superseded")

;; Data Variables
(define-data-var token-id-nonce uint u0)

;; Data Maps
(define-map certificates
  uint
  {
    holder: principal,
    issuer: principal,
    skill-id: (string-ascii 64),
    level: (optional (string-ascii 32)),
    score: (optional uint),
    issue-date: uint,
    expiry-date: (optional uint),
    status: (string-ascii 16),
    metadata-hash: (buff 32),
    metadata-cid: (optional (string-ascii 64)),
    prev-token-id: (optional uint)
  }
)

(define-map certificate-owners
  uint
  principal
)

(define-map holder-certificates
  principal
  (list 1000 uint)
)

(define-map issuer-certificates
  principal
  (list 1000 uint)
)

(define-map metadata-hash-to-token
  (buff 32)
  uint
)

;; Authorization check - can be expanded to integrate with issuer-registry
(define-read-only (is-authorized-issuer (issuer principal))
  (ok true)
)

;; Read-only functions
(define-read-only (get-certificate (token-id uint))
  (ok (map-get? certificates token-id))
)

(define-read-only (get-certificate-owner (token-id uint))
  (ok (map-get? certificate-owners token-id))
)

(define-read-only (get-holder-certificates (holder principal))
  (ok (default-to (list) (map-get? holder-certificates holder)))
)

(define-read-only (get-issuer-certificates (issuer principal))
  (ok (default-to (list) (map-get? issuer-certificates issuer)))
)

(define-read-only (get-token-by-hash (metadata-hash (buff 32)))
  (ok (map-get? metadata-hash-to-token metadata-hash))
)

(define-read-only (get-last-token-id)
  (ok (var-get token-id-nonce))
)

(define-read-only (is-certificate-valid (token-id uint))
  (let (
    (cert (unwrap! (map-get? certificates token-id) (err err-token-not-found)))
  )
    (ok (and
      (is-eq (get status cert) status-valid)
      (match (get expiry-date cert)
        expiry (>= expiry stacks-block-height)
        true
      )
    ))
  )
)

;; Private functions
(define-private (add-certificate-to-holder (holder principal) (token-id uint))
  (let (
    (current-list (default-to (list) (map-get? holder-certificates holder)))
  )
    (map-set holder-certificates holder (unwrap-panic (as-max-len? (append current-list token-id) u1000)))
  )
)

(define-private (add-certificate-to-issuer (issuer principal) (token-id uint))
  (let (
    (current-list (default-to (list) (map-get? issuer-certificates issuer)))
  )
    (map-set issuer-certificates issuer (unwrap-panic (as-max-len? (append current-list token-id) u1000)))
  )
)

;; Public functions
(define-public (mint-certificate
  (holder principal)
  (skill-id (string-ascii 64))
  (level (optional (string-ascii 32)))
  (score (optional uint))
  (issue-date uint)
  (expiry-date (optional uint))
  (metadata-hash (buff 32))
  (metadata-cid (optional (string-ascii 64)))
  (prev-token-id (optional uint))
)
  (let (
    (token-id (+ (var-get token-id-nonce) u1))
    (issuer tx-sender)
  )
    ;; Check authorization
    (unwrap-panic (is-authorized-issuer issuer))
    
    ;; Ensure metadata hash is unique
    (asserts! (is-none (map-get? metadata-hash-to-token metadata-hash)) err-already-exists)
    
    ;; Create certificate
    (map-set certificates token-id {
      holder: holder,
      issuer: issuer,
      skill-id: skill-id,
      level: level,
      score: score,
      issue-date: issue-date,
      expiry-date: expiry-date,
      status: status-valid,
      metadata-hash: metadata-hash,
      metadata-cid: metadata-cid,
      prev-token-id: prev-token-id
    })
    
    ;; Set ownership
    (map-set certificate-owners token-id holder)
    
    ;; Add to holder and issuer lists
    (add-certificate-to-holder holder token-id)
    (add-certificate-to-issuer issuer token-id)
    
    ;; Map metadata hash to token
    (map-set metadata-hash-to-token metadata-hash token-id)
    
    ;; Increment nonce
    (var-set token-id-nonce token-id)
    
    ;; Print event
    (print {
      event: "certificate-minted",
      token-id: token-id,
      holder: holder,
      issuer: issuer,
      skill-id: skill-id,
      metadata-hash: metadata-hash
    })
    
    (ok token-id)
  )
)

(define-public (revoke-certificate (token-id uint) (reason-code (string-ascii 64)))
  (let (
    (cert (unwrap! (map-get? certificates token-id) err-token-not-found))
  )
    ;; Only issuer can revoke
    (asserts! (is-eq tx-sender (get issuer cert)) err-not-issuer)
    
    ;; Update status
    (map-set certificates token-id (merge cert { status: status-revoked }))
    
    ;; Print event
    (print {
      event: "certificate-revoked",
      token-id: token-id,
      reason-code: reason-code,
      revoked-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (renew-certificate
  (prev-token-id uint)
  (holder principal)
  (skill-id (string-ascii 64))
  (level (optional (string-ascii 32)))
  (score (optional uint))
  (issue-date uint)
  (expiry-date (optional uint))
  (metadata-hash (buff 32))
  (metadata-cid (optional (string-ascii 64)))
)
  (let (
    (prev-cert (unwrap! (map-get? certificates prev-token-id) err-token-not-found))
    (new-token-id (+ (var-get token-id-nonce) u1))
  )
    ;; Only issuer can renew
    (asserts! (is-eq tx-sender (get issuer prev-cert)) err-not-issuer)
    
    ;; Mark previous certificate as superseded
    (map-set certificates prev-token-id (merge prev-cert { status: status-superseded }))
    
    ;; Mint new certificate with lineage
    (try! (mint-certificate
      holder
      skill-id
      level
      score
      issue-date
      expiry-date
      metadata-hash
      metadata-cid
      (some prev-token-id)
    ))
    
    ;; Print event
    (print {
      event: "certificate-renewed",
      prev-token-id: prev-token-id,
      new-token-id: new-token-id
    })
    
    (ok new-token-id)
  )
)

(define-public (extend-expiry (token-id uint) (new-expiry uint))
  (let (
    (cert (unwrap! (map-get? certificates token-id) err-token-not-found))
  )
    ;; Only issuer can extend
    (asserts! (is-eq tx-sender (get issuer cert)) err-not-issuer)
    
    ;; Update expiry date
    (map-set certificates token-id (merge cert { expiry-date: (some new-expiry) }))
    
    ;; Print event
    (print {
      event: "expiry-extended",
      token-id: token-id,
      new-expiry: new-expiry
    })
    
    (ok true)
  )
)

(define-public (mark-expired (token-id uint))
  (let (
    (cert (unwrap! (map-get? certificates token-id) err-token-not-found))
  )
    ;; Check if certificate has expiry date and is past it
    (match (get expiry-date cert)
      expiry
        (begin
          (asserts! (< expiry stacks-block-height) err-invalid-status)
          (map-set certificates token-id (merge cert { status: status-expired }))
          (ok true)
        )
      err-invalid-status
    )
  )
)

;; title: skill-certificate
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

