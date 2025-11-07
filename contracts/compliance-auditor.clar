;; title: compliance-auditor
;; version: 1.0.0
;; summary: Enforces governance rules for feature flags including ownership, expiry, and cleanup SLAs
;; description: This contract provides compliance enforcement for feature flags,
;;              ensuring proper ownership, tracking expiry dates, and managing
;;              cleanup schedules with audit trail capabilities.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-flag-not-found (err u201))
(define-constant err-flag-already-registered (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-expired (err u205))
(define-constant err-not-expired (err u206))

;; Compliance status constants
(define-constant compliance-good u1)
(define-constant compliance-warning u2)
(define-constant compliance-violation u3)
(define-constant compliance-expired u4)

;; Default SLA periods (in blocks)
(define-constant default-cleanup-sla u144000) ;; ~100 days at ~1 minute per block
(define-constant warning-threshold u14400)    ;; ~10 days warning before expiry

;; Data Variables
(define-data-var total-flags-tracked uint u0)
(define-data-var total-violations uint u0)
(define-data-var last-audit-block uint u0)

;; Data Maps

;; Main compliance registry
(define-map flag-compliance
  { flag-name: (string-ascii 64) }
  {
    owner: principal,
    expiry-date: uint,
    cleanup-sla: uint,
    created-at: uint,
    last-audit: uint,
    compliance-status: uint,
    violation-count: uint,
    notes: (string-utf8 256)
  }
)

;; Track ownership changes
(define-map ownership-history
  { flag-name: (string-ascii 64), transfer-id: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transferred-at: uint,
    transferred-by: principal
  }
)

;; Track ownership transfer count per flag
(define-map transfer-count
  { flag-name: (string-ascii 64) }
  { count: uint }
)

;; Track violation history
(define-map violation-log
  { flag-name: (string-ascii 64), violation-id: uint }
  {
    violation-type: (string-ascii 64),
    detected-at: uint,
    resolved: bool,
    resolved-at: (optional uint)
  }
)

;; Track violation count per flag
(define-map flag-violation-count
  { flag-name: (string-ascii 64) }
  { count: uint }
)

;; Track flags by owner for quick lookup
(define-map owner-flags
  { owner: principal, flag-name: (string-ascii 64) }
  { exists: bool }
)

;; Public Functions

;; Register a flag for compliance tracking
(define-public (register-flag-compliance
  (flag-name (string-ascii 64))
  (owner principal)
  (expiry-date uint)
  (notes (string-utf8 256)))
  (let
    (
      (existing-flag (map-get? flag-compliance { flag-name: flag-name }))
    )
    ;; Check if flag already registered
    (asserts! (is-none existing-flag) err-flag-already-registered)
    
    ;; Validate inputs
    (asserts! (> (len flag-name) u0) err-invalid-input)
    (asserts! (> expiry-date stacks-block-height) err-invalid-input)
    
    ;; Register flag
    (map-set flag-compliance
      { flag-name: flag-name }
      {
        owner: owner,
        expiry-date: expiry-date,
        cleanup-sla: default-cleanup-sla,
        created-at: stacks-block-height,
        last-audit: stacks-block-height,
        compliance-status: compliance-good,
        violation-count: u0,
        notes: notes
      }
    )
    
    ;; Add to owner index
    (map-set owner-flags
      { owner: owner, flag-name: flag-name }
      { exists: true }
    )
    
    ;; Update counters
    (var-set total-flags-tracked (+ (var-get total-flags-tracked) u1))
    (var-set last-audit-block stacks-block-height)
    
    (ok true)
  )
)

;; Update flag owner
(define-public (transfer-ownership
  (flag-name (string-ascii 64))
  (new-owner principal))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
      (current-owner (get owner flag-data))
      (transfer-id (default-to u0 (get count (map-get? transfer-count { flag-name: flag-name }))))
    )
    ;; Only current owner or contract owner can transfer
    (asserts! 
      (or 
        (is-eq tx-sender current-owner)
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Remove from old owner index
    (map-delete owner-flags { owner: current-owner, flag-name: flag-name })
    
    ;; Add to new owner index
    (map-set owner-flags { owner: new-owner, flag-name: flag-name } { exists: true })
    
    ;; Update flag owner
    (map-set flag-compliance
      { flag-name: flag-name }
      (merge flag-data { owner: new-owner, last-audit: stacks-block-height })
    )
    
    ;; Record ownership history
    (map-set ownership-history
      { flag-name: flag-name, transfer-id: transfer-id }
      {
        previous-owner: current-owner,
        new-owner: new-owner,
        transferred-at: stacks-block-height,
        transferred-by: tx-sender
      }
    )
    
    ;; Update transfer count
    (map-set transfer-count
      { flag-name: flag-name }
      { count: (+ transfer-id u1) }
    )
    
    (var-set last-audit-block stacks-block-height)
    (ok true)
  )
)

;; Update expiry date
(define-public (update-expiry-date
  (flag-name (string-ascii 64))
  (new-expiry-date uint))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only owner or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get owner flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Validate new date is in future
    (asserts! (> new-expiry-date stacks-block-height) err-invalid-input)
    
    ;; Update expiry
    (map-set flag-compliance
      { flag-name: flag-name }
      (merge flag-data { expiry-date: new-expiry-date, last-audit: stacks-block-height })
    )
    
    (var-set last-audit-block stacks-block-height)
    (ok true)
  )
)

;; Update cleanup SLA
(define-public (update-cleanup-sla
  (flag-name (string-ascii 64))
  (new-sla uint))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only owner or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get owner flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Validate SLA
    (asserts! (> new-sla u0) err-invalid-input)
    
    ;; Update SLA
    (map-set flag-compliance
      { flag-name: flag-name }
      (merge flag-data { cleanup-sla: new-sla, last-audit: stacks-block-height })
    )
    
    (var-set last-audit-block stacks-block-height)
    (ok true)
  )
)

;; Perform compliance audit on a flag
(define-public (audit-flag (flag-name (string-ascii 64)))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
      (new-status (calculate-compliance-status flag-data))
    )
    ;; Update compliance status
    (map-set flag-compliance
      { flag-name: flag-name }
      (merge flag-data 
        { 
          compliance-status: new-status, 
          last-audit: stacks-block-height 
        }
      )
    )
    
    ;; Log violation if needed
    (if (or (is-eq new-status compliance-violation) (is-eq new-status compliance-expired))
      (begin
        (log-violation flag-name new-status)
        (var-set total-violations (+ (var-get total-violations) u1))
      )
      true
    )
    
    (var-set last-audit-block stacks-block-height)
    (ok new-status)
  )
)

;; Mark violation as resolved
(define-public (resolve-violation
  (flag-name (string-ascii 64))
  (violation-id uint))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
      (violation (unwrap! 
        (map-get? violation-log { flag-name: flag-name, violation-id: violation-id })
        err-flag-not-found
      ))
    )
    ;; Only owner or contract owner can resolve
    (asserts! 
      (or 
        (is-eq tx-sender (get owner flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Mark as resolved
    (map-set violation-log
      { flag-name: flag-name, violation-id: violation-id }
      (merge violation { resolved: true, resolved-at: (some stacks-block-height) })
    )
    
    (ok true)
  )
)

;; Remove flag from compliance tracking
(define-public (remove-flag-compliance (flag-name (string-ascii 64)))
  (let
    (
      (flag-data (unwrap! (map-get? flag-compliance { flag-name: flag-name }) err-flag-not-found))
    )
    ;; Only owner or contract owner can remove
    (asserts! 
      (or 
        (is-eq tx-sender (get owner flag-data))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    ;; Remove from compliance tracking
    (map-delete flag-compliance { flag-name: flag-name })
    (map-delete owner-flags { owner: (get owner flag-data), flag-name: flag-name })
    
    (var-set total-flags-tracked (- (var-get total-flags-tracked) u1))
    (ok true)
  )
)

;; Read-Only Functions

;; Get compliance details for a flag
(define-read-only (get-compliance-status (flag-name (string-ascii 64)))
  (ok (map-get? flag-compliance { flag-name: flag-name }))
)

;; Check if flag is compliant
(define-read-only (is-compliant? (flag-name (string-ascii 64)))
  (match (map-get? flag-compliance { flag-name: flag-name })
    flag-data (ok (is-eq (get compliance-status flag-data) compliance-good))
    (err err-flag-not-found)
  )
)

;; Check if flag is expired
(define-read-only (is-expired? (flag-name (string-ascii 64)))
  (match (map-get? flag-compliance { flag-name: flag-name })
    flag-data (ok (>= stacks-block-height (get expiry-date flag-data)))
    (err err-flag-not-found)
  )
)

;; Get days until expiry (in blocks)
(define-read-only (blocks-until-expiry (flag-name (string-ascii 64)))
  (match (map-get? flag-compliance { flag-name: flag-name })
    flag-data 
      (if (>= stacks-block-height (get expiry-date flag-data))
        (ok u0)
        (ok (- (get expiry-date flag-data) stacks-block-height))
      )
    (err err-flag-not-found)
  )
)

;; Check if owner has flag
(define-read-only (owner-has-flag? (owner principal) (flag-name (string-ascii 64)))
  (default-to false (get exists (map-get? owner-flags { owner: owner, flag-name: flag-name })))
)

;; Get ownership history
(define-read-only (get-ownership-history (flag-name (string-ascii 64)) (transfer-id uint))
  (ok (map-get? ownership-history { flag-name: flag-name, transfer-id: transfer-id }))
)

;; Get violation log entry
(define-read-only (get-violation (flag-name (string-ascii 64)) (violation-id uint))
  (ok (map-get? violation-log { flag-name: flag-name, violation-id: violation-id }))
)

;; Get total flags tracked
(define-read-only (get-total-flags-tracked)
  (ok (var-get total-flags-tracked))
)

;; Get total violations
(define-read-only (get-total-violations)
  (ok (var-get total-violations))
)

;; Get last audit block
(define-read-only (get-last-audit-block)
  (ok (var-get last-audit-block))
)

;; Private Functions

;; Calculate compliance status based on expiry and SLA
(define-private (calculate-compliance-status (flag-data (tuple 
  (owner principal)
  (expiry-date uint)
  (cleanup-sla uint)
  (created-at uint)
  (last-audit uint)
  (compliance-status uint)
  (violation-count uint)
  (notes (string-utf8 256)))))
  (let
    (
      (expiry (get expiry-date flag-data))
      (blocks-remaining (if (> expiry stacks-block-height) (- expiry stacks-block-height) u0))
    )
    (if (>= stacks-block-height expiry)
      compliance-expired
      (if (<= blocks-remaining warning-threshold)
        compliance-warning
        compliance-good
      )
    )
  )
)

;; Log a compliance violation
(define-private (log-violation (flag-name (string-ascii 64)) (status uint))
  (let
    (
      (violation-id (default-to u0 (get count (map-get? flag-violation-count { flag-name: flag-name }))))
      (violation-type (if (is-eq status compliance-expired) "EXPIRED" "VIOLATION"))
    )
    ;; Record violation
    (map-set violation-log
      { flag-name: flag-name, violation-id: violation-id }
      {
        violation-type: violation-type,
        detected-at: stacks-block-height,
        resolved: false,
        resolved-at: none
      }
    )
    
    ;; Update violation count
    (map-set flag-violation-count
      { flag-name: flag-name }
      { count: (+ violation-id u1) }
    )
    
    ;; Update flag violation count
    (match (map-get? flag-compliance { flag-name: flag-name })
      flag-data
        (map-set flag-compliance
          { flag-name: flag-name }
          (merge flag-data { violation-count: (+ (get violation-count flag-data) u1) })
        )
      false
    )
  )
)

