;; portfolio-index.clar
;; Indexes certificates by holder, issuer, skill taxonomy, and status
;; Powers user portfolios, exports, and recruiter views

;; Constants
(define-constant err-not-found (err u400))
(define-constant err-unauthorized (err u401))
(define-constant err-invalid-page (err u402))
(define-constant err-invalid-filter (err u403))

(define-constant max-results-per-page u50)

;; Data Variables
(define-data-var total-certificates-indexed uint u0)

;; Index Maps
(define-map holder-index
  principal
  (list 1000 uint)
)

(define-map issuer-index
  principal
  (list 1000 uint)
)

(define-map skill-index
  (string-ascii 64)
  (list 1000 uint)
)

(define-map status-index
  (string-ascii 16)
  (list 1000 uint)
)

(define-map holder-skill-index
  { holder: principal, skill-id: (string-ascii 64) }
  (list 100 uint)
)

(define-map issuer-skill-index
  { issuer: principal, skill-id: (string-ascii 64) }
  (list 100 uint)
)

;; Certificate metadata cache for quick lookups
(define-map certificate-metadata
  uint
  {
    holder: principal,
    issuer: principal,
    skill-id: (string-ascii 64),
    status: (string-ascii 16),
    issue-date: uint,
    expiry-date: (optional uint),
    level: (optional (string-ascii 32)),
    score: (optional uint)
  }
)

;; Taxonomy mapping (skill families)
(define-map skill-taxonomy
  (string-ascii 64)
  {
    family: (string-ascii 64),
    category: (string-ascii 64),
    tags: (list 10 (string-ascii 32))
  }
)

;; Statistics tracking
(define-map holder-stats
  principal
  {
    total-certificates: uint,
    valid-certificates: uint,
    expired-certificates: uint,
    revoked-certificates: uint
  }
)

(define-map issuer-stats
  principal
  {
    total-issued: uint,
    active-certificates: uint
  }
)

;; Read-only functions
(define-read-only (get-holder-certificates (holder principal) (page uint))
  (let (
    (cert-list (default-to (list) (map-get? holder-index holder)))
    (start-idx (* page max-results-per-page))
  )
    (ok {
      certificates: cert-list,
      page: page,
      total: (len cert-list)
    })
  )
)

(define-read-only (get-issuer-certificates (issuer principal) (page uint))
  (let (
    (cert-list (default-to (list) (map-get? issuer-index issuer)))
    (start-idx (* page max-results-per-page))
  )
    (ok {
      certificates: cert-list,
      page: page,
      total: (len cert-list)
    })
  )
)

(define-read-only (get-skill-certificates (skill-id (string-ascii 64)) (page uint))
  (let (
    (cert-list (default-to (list) (map-get? skill-index skill-id)))
  )
    (ok {
      certificates: cert-list,
      skill-id: skill-id,
      page: page,
      total: (len cert-list)
    })
  )
)

(define-read-only (get-status-certificates (status (string-ascii 16)) (page uint))
  (let (
    (cert-list (default-to (list) (map-get? status-index status)))
  )
    (ok {
      certificates: cert-list,
      status: status,
      page: page,
      total: (len cert-list)
    })
  )
)

(define-read-only (get-holder-skill-certificates
  (holder principal)
  (skill-id (string-ascii 64))
)
  (ok (default-to (list) (map-get? holder-skill-index { holder: holder, skill-id: skill-id })))
)

(define-read-only (get-issuer-skill-certificates
  (issuer principal)
  (skill-id (string-ascii 64))
)
  (ok (default-to (list) (map-get? issuer-skill-index { issuer: issuer, skill-id: skill-id })))
)

(define-read-only (get-certificate-metadata-by-id (token-id uint))
  (ok (map-get? certificate-metadata token-id))
)

(define-read-only (get-holder-stats (holder principal))
  (ok (map-get? holder-stats holder))
)

(define-read-only (get-issuer-stats (issuer principal))
  (ok (map-get? issuer-stats issuer))
)

(define-read-only (get-skill-taxonomy (skill-id (string-ascii 64)))
  (ok (map-get? skill-taxonomy skill-id))
)

(define-read-only (get-total-indexed)
  (ok (var-get total-certificates-indexed))
)

(define-read-only (search-by-holder-and-status
  (holder principal)
  (status (string-ascii 16))
)
  (let (
    (holder-certs (default-to (list) (map-get? holder-index holder)))
  )
    (ok {
      holder: holder,
      status: status,
      certificates: holder-certs,
      note: "Filter by status in application layer"
    })
  )
)

(define-read-only (get-portfolio-summary (holder principal))
  (let (
    (stats (default-to
      { total-certificates: u0, valid-certificates: u0, expired-certificates: u0, revoked-certificates: u0 }
      (map-get? holder-stats holder)
    ))
    (certs (default-to (list) (map-get? holder-index holder)))
  )
    (ok {
      holder: holder,
      total-certificates: (get total-certificates stats),
      valid-certificates: (get valid-certificates stats),
      expired-certificates: (get expired-certificates stats),
      revoked-certificates: (get revoked-certificates stats),
      certificate-ids: certs
    })
  )
)

;; Private helper functions
(define-private (add-to-list-safe (item uint) (existing-list (list 1000 uint)))
  (unwrap-panic (as-max-len? (append existing-list item) u1000))
)

(define-private (add-to-small-list-safe (item uint) (existing-list (list 100 uint)))
  (unwrap-panic (as-max-len? (append existing-list item) u100))
)

;; Public write functions
(define-public (index-certificate
  (token-id uint)
  (holder principal)
  (issuer principal)
  (skill-id (string-ascii 64))
  (status (string-ascii 16))
  (issue-date uint)
  (expiry-date (optional uint))
  (level (optional (string-ascii 32)))
  (score (optional uint))
)
  (begin
    ;; Store certificate metadata
    (map-set certificate-metadata token-id {
      holder: holder,
      issuer: issuer,
      skill-id: skill-id,
      status: status,
      issue-date: issue-date,
      expiry-date: expiry-date,
      level: level,
      score: score
    })
    
    ;; Update holder index
    (map-set holder-index holder
      (add-to-list-safe token-id (default-to (list) (map-get? holder-index holder)))
    )
    
    ;; Update issuer index
    (map-set issuer-index issuer
      (add-to-list-safe token-id (default-to (list) (map-get? issuer-index issuer)))
    )
    
    ;; Update skill index
    (map-set skill-index skill-id
      (add-to-list-safe token-id (default-to (list) (map-get? skill-index skill-id)))
    )
    
    ;; Update status index
    (map-set status-index status
      (add-to-list-safe token-id (default-to (list) (map-get? status-index status)))
    )
    
    ;; Update composite indexes
    (map-set holder-skill-index { holder: holder, skill-id: skill-id }
      (add-to-small-list-safe token-id
        (default-to (list) (map-get? holder-skill-index { holder: holder, skill-id: skill-id }))
      )
    )
    
    (map-set issuer-skill-index { issuer: issuer, skill-id: skill-id }
      (add-to-small-list-safe token-id
        (default-to (list) (map-get? issuer-skill-index { issuer: issuer, skill-id: skill-id }))
      )
    )
    
    ;; Update statistics
    (unwrap-panic (update-holder-stats holder status true))
    (unwrap-panic (update-issuer-stats issuer true))
    
    ;; Increment total count
    (var-set total-certificates-indexed (+ (var-get total-certificates-indexed) u1))
    
    ;; Print event
    (print {
      event: "certificate-indexed",
      token-id: token-id,
      holder: holder,
      issuer: issuer,
      skill-id: skill-id
    })
    
    (ok true)
  )
)

(define-public (update-certificate-status
  (token-id uint)
  (old-status (string-ascii 16))
  (new-status (string-ascii 16))
)
  (match (map-get? certificate-metadata token-id)
    metadata
      (begin
        ;; Update metadata
        (map-set certificate-metadata token-id (merge metadata { status: new-status }))
        
        ;; Update holder stats
        (unwrap-panic (update-holder-stats (get holder metadata) old-status false))
        (unwrap-panic (update-holder-stats (get holder metadata) new-status true))
        
        ;; Print event
        (print {
          event: "certificate-status-updated",
          token-id: token-id,
          old-status: old-status,
          new-status: new-status
        })
        
        (ok true)
      )
    (err err-not-found)
  )
)

(define-public (register-skill-taxonomy
  (skill-id (string-ascii 64))
  (family (string-ascii 64))
  (category (string-ascii 64))
  (tags (list 10 (string-ascii 32)))
)
  (begin
    (map-set skill-taxonomy skill-id {
      family: family,
      category: category,
      tags: tags
    })
    
    (print {
      event: "taxonomy-registered",
      skill-id: skill-id,
      family: family
    })
    
    (ok true)
  )
)

;; Private stats update functions
(define-private (update-holder-stats (holder principal) (status (string-ascii 16)) (increment bool))
  (let (
    (current-stats (default-to
      { total-certificates: u0, valid-certificates: u0, expired-certificates: u0, revoked-certificates: u0 }
      (map-get? holder-stats holder)
    ))
    (delta (if increment u1 u0))
    (neg-delta (if increment u0 u1))
  )
    (map-set holder-stats holder
      (if (is-eq status "valid")
        (merge current-stats {
          total-certificates: (if increment (+ (get total-certificates current-stats) u1) (get total-certificates current-stats)),
          valid-certificates: (if increment (+ (get valid-certificates current-stats) u1) (- (get valid-certificates current-stats) u1))
        })
        (if (is-eq status "expired")
          (merge current-stats {
            total-certificates: (if increment (+ (get total-certificates current-stats) u1) (get total-certificates current-stats)),
            expired-certificates: (if increment (+ (get expired-certificates current-stats) u1) (- (get expired-certificates current-stats) u1))
          })
          (if (is-eq status "revoked")
            (merge current-stats {
              total-certificates: (if increment (+ (get total-certificates current-stats) u1) (get total-certificates current-stats)),
              revoked-certificates: (if increment (+ (get revoked-certificates current-stats) u1) (- (get revoked-certificates current-stats) u1))
            })
            current-stats
          )
        )
      )
    )
    (ok true)
  )
)

(define-private (update-issuer-stats (issuer principal) (increment bool))
  (let (
    (current-stats (default-to
      { total-issued: u0, active-certificates: u0 }
      (map-get? issuer-stats issuer)
    ))
  )
    (map-set issuer-stats issuer {
      total-issued: (if increment (+ (get total-issued current-stats) u1) (get total-issued current-stats)),
      active-certificates: (if increment (+ (get active-certificates current-stats) u1) (get active-certificates current-stats))
    })
    (ok true)
  )
)

;; title: portfolio-index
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

