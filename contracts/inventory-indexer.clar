;; title: inventory-indexer
;; version: 1.0.0
;; summary: Discovers and catalogs feature flags across repositories and services
;; description: This contract manages a decentralized registry of feature flags,
;;              allowing multiple services to register, update, and query flags
;;              across distributed systems.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-flag-not-found (err u101))
(define-constant err-flag-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))

;; Flag status constants
(define-constant status-active u1)
(define-constant status-deprecated u2)
(define-constant status-archived u3)

;; Data Variables
(define-data-var total-flags uint u0)
(define-data-var last-indexed-block uint u0)

;; Data Maps
;; Main flag registry: maps flag-name to flag details
(define-map flags
  { flag-name: (string-ascii 64) }
  {
    repository: (string-ascii 128),
    service-name: (string-ascii 64),
    environment: (string-ascii 32),
    status: uint,
    created-at: uint,
    last-updated: uint,
    registered-by: principal,
    description: (string-utf8 256)
  }
)

;; Index by repository for quick lookups
(define-map repository-flags
  { repository: (string-ascii 128), flag-name: (string-ascii 64) }
  { exists: bool }
)

;; Index by service for quick lookups
(define-map service-flags
  { service-name: (string-ascii 64), flag-name: (string-ascii 64) }
  { exists: bool }
)

;; Track flag count per repository
(define-map repository-count
  { repository: (string-ascii 128) }
  { count: uint }
)

;; Track flag count per service
(define-map service-count
  { service-name: (string-ascii 64) }
  { count: uint }
)

;; Public Functions

;; Register a new feature flag
(define-public (register-flag 
  (flag-name (string-ascii 64))
  (repository (string-ascii 128))
  (service-name (string-ascii 64))
  (environment (string-ascii 32))
  (description (string-utf8 256)))
  (let
    (
      (existing-flag (map-get? flags { flag-name: flag-name }))
    )
    ;; Check if flag already exists
    (asserts! (is-none existing-flag) err-flag-already-exists)
    
    ;; Validate inputs
    (asserts! (> (len flag-name) u0) err-invalid-input)
    (asserts! (> (len repository) u0) err-invalid-input)
    (asserts! (> (len service-name) u0) err-invalid-input)
    
    ;; Store flag details
    (map-set flags
      { flag-name: flag-name }
      {
        repository: repository,
        service-name: service-name,
        environment: environment,
        status: status-active,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        registered-by: tx-sender,
        description: description
      }
    )
    
    ;; Update indices
    (map-set repository-flags
      { repository: repository, flag-name: flag-name }
      { exists: true }
    )
    
    (map-set service-flags
      { service-name: service-name, flag-name: flag-name }
      { exists: true }
    )
    
    ;; Update counters
    (update-repository-count repository true)
    (update-service-count service-name true)
    (var-set total-flags (+ (var-get total-flags) u1))
    (var-set last-indexed-block stacks-block-height)
    
    (ok true)
  )
)

;; Update flag status
(define-public (update-flag-status
  (flag-name (string-ascii 64))
  (new-status uint))
  (let
    (
      (flag-data (unwrap! (map-get? flags { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only the registrar or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get registered-by flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Validate status
    (asserts! 
      (or 
        (is-eq new-status status-active)
        (or 
          (is-eq new-status status-deprecated)
          (is-eq new-status status-archived)
        )
      )
      err-invalid-input
    )
    
    ;; Update flag
    (map-set flags
      { flag-name: flag-name }
      (merge flag-data { status: new-status, last-updated: stacks-block-height })
    )
    
    (var-set last-indexed-block stacks-block-height)
    (ok true)
  )
)

;; Update flag metadata
(define-public (update-flag-metadata
  (flag-name (string-ascii 64))
  (new-environment (string-ascii 32))
  (new-description (string-utf8 256)))
  (let
    (
      (flag-data (unwrap! (map-get? flags { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only the registrar or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get registered-by flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Update flag
    (map-set flags
      { flag-name: flag-name }
      (merge flag-data 
        { 
          environment: new-environment, 
          description: new-description,
          last-updated: stacks-block-height 
        }
      )
    )
    
    (var-set last-indexed-block stacks-block-height)
    (ok true)
  )
)

;; Remove a flag from the registry
(define-public (remove-flag (flag-name (string-ascii 64)))
  (let
    (
      (flag-data (unwrap! (map-get? flags { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only the registrar or contract owner can remove
    (asserts! 
      (or 
        (is-eq tx-sender (get registered-by flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Remove from main registry
    (map-delete flags { flag-name: flag-name })
    
    ;; Remove from indices
    (map-delete repository-flags 
      { repository: (get repository flag-data), flag-name: flag-name }
    )
    (map-delete service-flags 
      { service-name: (get service-name flag-data), flag-name: flag-name }
    )
    
    ;; Update counters
    (update-repository-count (get repository flag-data) false)
    (update-service-count (get service-name flag-data) false)
    (var-set total-flags (- (var-get total-flags) u1))
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get flag details by name
(define-read-only (get-flag (flag-name (string-ascii 64)))
  (ok (map-get? flags { flag-name: flag-name }))
)

;; Check if flag exists in repository
(define-read-only (flag-exists-in-repository?
  (repository (string-ascii 128))
  (flag-name (string-ascii 64)))
  (default-to 
    false
    (get exists (map-get? repository-flags { repository: repository, flag-name: flag-name }))
  )
)

;; Check if flag exists for service
(define-read-only (flag-exists-for-service?
  (service-name (string-ascii 64))
  (flag-name (string-ascii 64)))
  (default-to 
    false
    (get exists (map-get? service-flags { service-name: service-name, flag-name: flag-name }))
  )
)

;; Get total number of flags
(define-read-only (get-total-flags)
  (ok (var-get total-flags))
)

;; Get flag count for repository
(define-read-only (get-repository-flag-count (repository (string-ascii 128)))
  (ok (default-to u0 (get count (map-get? repository-count { repository: repository }))))
)

;; Get flag count for service
(define-read-only (get-service-flag-count (service-name (string-ascii 64)))
  (ok (default-to u0 (get count (map-get? service-count { service-name: service-name }))))
)

;; Get last indexed block
(define-read-only (get-last-indexed-block)
  (ok (var-get last-indexed-block))
)

;; Check if caller is contract owner
(define-read-only (is-contract-owner (caller principal))
  (is-eq caller contract-owner)
)

;; Private Functions

;; Update repository flag count
(define-private (update-repository-count (repository (string-ascii 128)) (increment bool))
  (let
    (
      (current-count (default-to u0 (get count (map-get? repository-count { repository: repository }))))
    )
    (map-set repository-count
      { repository: repository }
      { count: (if increment (+ current-count u1) (- current-count u1)) }
    )
  )
)

;; Update service flag count
(define-private (update-service-count (service-name (string-ascii 64)) (increment bool))
  (let
    (
      (current-count (default-to u0 (get count (map-get? service-count { service-name: service-name }))))
    )
    (map-set service-count
      { service-name: service-name }
      { count: (if increment (+ current-count u1) (- current-count u1)) }
    )
  )
)

