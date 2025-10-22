;; verification.clar
;; Public read-only verification endpoints
;; Validates certificate authenticity and status by tokenId or metadata hash

;; Constants
(define-constant err-certificate-not-found (err u300))
(define-constant err-invalid-status (err u301))
(define-constant err-expired (err u302))
(define-constant err-revoked (err u303))
(define-constant err-superseded (err u304))
(define-constant err-invalid-hash (err u305))

;; Status constants
(define-constant status-valid "valid")
(define-constant status-revoked "revoked")
(define-constant status-expired "expired")
(define-constant status-superseded "superseded")

;; Mock certificate storage (in production, would integrate with skill-certificate contract)
(define-map verification-cache
  uint
  {
    exists: bool,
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

(define-map hash-to-token-cache
  (buff 32)
  uint
)

(define-map verification-logs
  uint
  {
    verifier: principal,
    timestamp: uint,
    result: (string-ascii 16)
  }
)

(define-data-var verification-count uint u0)

;; Core verification functions
(define-read-only (get-by-token (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (ok {
        exists: (get exists cert),
        status: (get status cert),
        holder: (get holder cert),
        issuer: (get issuer cert),
        skill-id: (get skill-id cert),
        level: (get level cert),
        score: (get score cert),
        issue-date: (get issue-date cert),
        expiry-date: (get expiry-date cert),
        metadata-hash: (get metadata-hash cert),
        metadata-cid: (get metadata-cid cert),
        prev-token-id: (get prev-token-id cert)
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (verify-by-hash (metadata-hash (buff 32)))
  (match (map-get? hash-to-token-cache metadata-hash)
    token-id
      (get-by-token token-id)
    (err err-certificate-not-found)
  )
)

(define-read-only (check-certificate-status (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (let (
        (status (get status cert))
        (expiry (get expiry-date cert))
      )
        (ok {
          status: status,
          is-valid: (and
            (is-eq status status-valid)
            (match expiry
              exp-date (>= exp-date stacks-block-height)
              true
            )
          ),
          is-expired: (match expiry
            exp-date (< exp-date stacks-block-height)
            false
          ),
          is-revoked: (is-eq status status-revoked),
          is-superseded: (is-eq status status-superseded)
        })
      )
    (err err-certificate-not-found)
  )
)

(define-read-only (verify-certificate-full (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (let (
        (status (get status cert))
        (expiry (get expiry-date cert))
        (is-valid (and
          (is-eq status status-valid)
          (match expiry
            exp-date (>= exp-date stacks-block-height)
            true
          )
        ))
      )
        (ok {
          certificate: cert,
          verification-result: {
            valid: is-valid,
            status: status,
            reason: (if is-valid
              "valid"
              (if (is-eq status status-revoked)
                "revoked"
                (if (is-eq status status-superseded)
                  "superseded"
                  (if (match expiry exp-date (< exp-date stacks-block-height) false)
                    "expired"
                    "invalid"
                  )
                )
              )
            )
          },
          verified-at: stacks-block-height
        })
      )
    (err err-certificate-not-found)
  )
)

(define-read-only (verify-by-holder-and-skill (holder principal) (skill-id (string-ascii 64)))
  (ok {
    holder: holder,
    skill-id: skill-id,
    note: "Batch verification not implemented in read-only - use portfolio-index"
  })
)

(define-read-only (get-issuer-info (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (ok {
        issuer: (get issuer cert),
        issue-date: (get issue-date cert),
        certificates-issued: u0  ;; Would integrate with issuer-registry
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (get-holder-info (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (ok {
        holder: (get holder cert),
        skill-id: (get skill-id cert),
        level: (get level cert),
        score: (get score cert)
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (get-certificate-metadata (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (ok {
        metadata-hash: (get metadata-hash cert),
        metadata-cid: (get metadata-cid cert),
        skill-id: (get skill-id cert),
        issue-date: (get issue-date cert)
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (check-expiry (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (match (get expiry-date cert)
        expiry
          (ok {
            has-expiry: true,
            expiry-date: expiry,
            is-expired: (< expiry stacks-block-height),
            blocks-until-expiry: (if (>= expiry stacks-block-height)
              (- expiry stacks-block-height)
              u0
            )
          })
        (ok {
          has-expiry: false,
          expiry-date: u0,
          is-expired: false,
          blocks-until-expiry: u0
        })
      )
    (err err-certificate-not-found)
  )
)

(define-read-only (get-certificate-lineage (token-id uint))
  (match (map-get? verification-cache token-id)
    cert
      (ok {
        token-id: token-id,
        prev-token-id: (get prev-token-id cert),
        has-previous: (is-some (get prev-token-id cert)),
        is-renewal: (is-some (get prev-token-id cert))
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (validate-hash (metadata-hash (buff 32)) (expected-token-id uint))
  (match (map-get? hash-to-token-cache metadata-hash)
    token-id
      (ok {
        valid: (is-eq token-id expected-token-id),
        found-token-id: token-id,
        expected-token-id: expected-token-id
      })
    (err err-certificate-not-found)
  )
)

(define-read-only (get-verification-count)
  (ok (var-get verification-count))
)

;; Public write functions for logging verification attempts
(define-public (log-verification (token-id uint) (result (string-ascii 16)))
  (let (
    (log-id (var-get verification-count))
  )
    (map-set verification-logs log-id {
      verifier: tx-sender,
      timestamp: stacks-block-height,
      result: result
    })
    
    (var-set verification-count (+ log-id u1))
    
    (print {
      event: "verification-logged",
      token-id: token-id,
      verifier: tx-sender,
      result: result
    })
    
    (ok log-id)
  )
)

;; Helper function to cache certificate data (for testing/demo purposes)
(define-public (cache-certificate
  (token-id uint)
  (holder principal)
  (issuer principal)
  (skill-id (string-ascii 64))
  (level (optional (string-ascii 32)))
  (score (optional uint))
  (issue-date uint)
  (expiry-date (optional uint))
  (status (string-ascii 16))
  (metadata-hash (buff 32))
  (metadata-cid (optional (string-ascii 64)))
  (prev-token-id (optional uint))
)
  (begin
    (map-set verification-cache token-id {
      exists: true,
      holder: holder,
      issuer: issuer,
      skill-id: skill-id,
      level: level,
      score: score,
      issue-date: issue-date,
      expiry-date: expiry-date,
      status: status,
      metadata-hash: metadata-hash,
      metadata-cid: metadata-cid,
      prev-token-id: prev-token-id
    })
    
    (map-set hash-to-token-cache metadata-hash token-id)
    
    (ok true)
  )
)

;; Batch verification helper
(define-read-only (batch-verify (token-ids (list 10 uint)))
  (ok (map check-certificate-status-safe token-ids))
)

(define-private (check-certificate-status-safe (token-id uint))
  (match (check-certificate-status token-id)
    success success
    error {
      status: "error",
      is-valid: false,
      is-expired: false,
      is-revoked: false,
      is-superseded: false
    }
  )
)

;; QR verification endpoint
(define-read-only (qr-verify (token-id uint))
  (match (verify-certificate-full token-id)
    result
      (ok {
        valid: (get valid (get verification-result result)),
        status: (get status (get verification-result result)),
        reason: (get reason (get verification-result result)),
        issuer: (get issuer (get certificate result)),
        skill-id: (get skill-id (get certificate result)),
        issue-date: (get issue-date (get certificate result)),
        expiry-date: (get expiry-date (get certificate result))
      })
    error (err err-certificate-not-found)
  )
)

;; title: verification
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

