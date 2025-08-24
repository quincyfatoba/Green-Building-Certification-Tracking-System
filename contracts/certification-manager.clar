;; LEED Certification Management Contract
;; Handles LEED certification levels, scoring, and compliance verification

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-BUILDING-NOT-FOUND (err u201))
(define-constant ERR-CERTIFICATION-NOT-FOUND (err u202))
(define-constant ERR-INVALID-INPUT (err u203))
(define-constant ERR-INSUFFICIENT-POINTS (err u204))
(define-constant ERR-CERTIFICATION-EXPIRED (err u205))
(define-constant ERR-ALREADY-CERTIFIED (err u206))

;; LEED Point Requirements
(define-constant LEED-CERTIFIED-MIN u40)
(define-constant LEED-SILVER-MIN u50)
(define-constant LEED-GOLD-MIN u60)
(define-constant LEED-PLATINUM-MIN u80)
(define-constant MAX-LEED-POINTS u110)

;; Certification validity period (blocks - approximately 3 years)
(define-constant CERTIFICATION-VALIDITY-PERIOD u157680)

;; Data Variables
(define-data-var next-certification-id uint u1)
(define-data-var authorized-assessors (list 10 principal) (list))

;; Data Maps
(define-map certifications
  { certification-id: uint }
  {
    building-id: uint,
    certification-level: (string-ascii 20),
    total-points: uint,
    ea-points: uint,  ;; Energy and Atmosphere
    we-points: uint,  ;; Water Efficiency
    mr-points: uint,  ;; Materials and Resources
    eq-points: uint,  ;; Indoor Environmental Quality
    id-points: uint,  ;; Innovation in Design
    assessor: principal,
    certification-date: uint,
    expiry-date: uint,
    is-active: bool,
    renewal-count: uint
  }
)

(define-map building-certifications
  { building-id: uint }
  { current-certification-id: uint }
)

(define-map certification-history
  { building-id: uint, sequence: uint }
  { certification-id: uint }
)

(define-map building-certification-count
  { building-id: uint }
  { count: uint }
)

(define-map assessor-certifications
  { assessor: principal }
  { certification-count: uint }
)

(define-map renewal-reminders
  { building-id: uint }
  {
    reminder-date: uint,
    notification-sent: bool,
    renewal-required: bool
  }
)

;; Private Functions
(define-private (is-authorized-assessor (assessor principal))
  (or
    (is-eq assessor CONTRACT-OWNER)
    (is-some (index-of (var-get authorized-assessors) assessor))
  )
)

(define-private (calculate-certification-level (total-points uint))
  (if (>= total-points LEED-PLATINUM-MIN)
    "Platinum"
    (if (>= total-points LEED-GOLD-MIN)
      "Gold"
      (if (>= total-points LEED-SILVER-MIN)
        "Silver"
        (if (>= total-points LEED-CERTIFIED-MIN)
          "Certified"
          "None"
        )
      )
    )
  )
)

(define-private (is-valid-point-allocation
  (ea-points uint)
  (we-points uint)
  (mr-points uint)
  (eq-points uint)
  (id-points uint)
)
  (let ((total (+ ea-points we-points mr-points eq-points id-points)))
    (and
      (<= ea-points u33)  ;; Max EA points
      (<= we-points u12)  ;; Max WE points
      (<= mr-points u13)  ;; Max MR points
      (<= eq-points u16)  ;; Max EQ points
      (<= id-points u6)   ;; Max ID points
      (<= total MAX-LEED-POINTS)
      (> total u0)
    )
  )
)

(define-private (increment-assessor-count (assessor principal))
  (let ((current-count (default-to u0 (get certification-count (map-get? assessor-certifications { assessor: assessor })))))
    (map-set assessor-certifications
      { assessor: assessor }
      { certification-count: (+ current-count u1) }
    )
  )
)

(define-private (add-to-certification-history (building-id uint) (certification-id uint))
  (let ((current-count (default-to u0 (get count (map-get? building-certification-count { building-id: building-id })))))
    (map-set certification-history
      { building-id: building-id, sequence: current-count }
      { certification-id: certification-id }
    )
    (map-set building-certification-count
      { building-id: building-id }
      { count: (+ current-count u1) }
    )
  )
)

;; Public Functions

;; Add authorized assessor (only contract owner)
(define-public (add-authorized-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (< (len (var-get authorized-assessors)) u10) ERR-INVALID-INPUT)
    (asserts! (is-none (index-of (var-get authorized-assessors) assessor)) ERR-INVALID-INPUT)

    (var-set authorized-assessors
      (unwrap! (as-max-len? (append (var-get authorized-assessors) assessor) u10) ERR-INVALID-INPUT)
    )
    (ok true)
  )
)

;; Remove authorized assessor (only contract owner)
(define-public (remove-authorized-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (var-set authorized-assessors
      (filter is-not-target-assessor (var-get authorized-assessors))
    )
    (ok true)
  )
)

(define-private (is-not-target-assessor (assessor principal))
  (not (is-eq assessor (unwrap-panic (element-at (var-get authorized-assessors) u0))))
)

;; Submit certification assessment
(define-public (submit-certification
  (building-id uint)
  (ea-points uint)
  (we-points uint)
  (mr-points uint)
  (eq-points uint)
  (id-points uint)
)
  (let
    (
      (certification-id (var-get next-certification-id))
      (total-points (+ ea-points we-points mr-points eq-points id-points))
      (certification-level (calculate-certification-level total-points))
      (current-block block-height)
      (expiry-date (+ current-block CERTIFICATION-VALIDITY-PERIOD))
    )
    ;; Check authorization
    (asserts! (is-authorized-assessor tx-sender) ERR-NOT-AUTHORIZED)

    ;; Validate point allocation
    (asserts! (is-valid-point-allocation ea-points we-points mr-points eq-points id-points) ERR-INVALID-INPUT)

    ;; Check minimum points for certification
    (asserts! (>= total-points LEED-CERTIFIED-MIN) ERR-INSUFFICIENT-POINTS)

    ;; Create certification record
    (map-set certifications
      { certification-id: certification-id }
      {
        building-id: building-id,
        certification-level: certification-level,
        total-points: total-points,
        ea-points: ea-points,
        we-points: we-points,
        mr-points: mr-points,
        eq-points: eq-points,
        id-points: id-points,
        assessor: tx-sender,
        certification-date: current-block,
        expiry-date: expiry-date,
        is-active: true,
        renewal-count: u0
      }
    )

    ;; Update building's current certification
    (map-set building-certifications
      { building-id: building-id }
      { current-certification-id: certification-id }
    )

    ;; Add to certification history
    (add-to-certification-history building-id certification-id)

    ;; Update assessor count
    (increment-assessor-count tx-sender)

    ;; Set renewal reminder
    (map-set renewal-reminders
      { building-id: building-id }
      {
        reminder-date: (- expiry-date u26280), ;; 6 months before expiry
        notification-sent: false,
        renewal-required: false
      }
    )

    ;; Increment next certification ID
    (var-set next-certification-id (+ certification-id u1))

    (ok certification-id)
  )
)

;; Renew existing certification
(define-public (renew-certification
  (building-id uint)
  (ea-points uint)
  (we-points uint)
  (mr-points uint)
  (eq-points uint)
  (id-points uint)
)
  (let
    (
      (current-cert-ref (unwrap! (map-get? building-certifications { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
      (current-cert-id (get current-certification-id current-cert-ref))
      (current-cert (unwrap! (map-get? certifications { certification-id: current-cert-id }) ERR-CERTIFICATION-NOT-FOUND))
      (certification-id (var-get next-certification-id))
      (total-points (+ ea-points we-points mr-points eq-points id-points))
      (certification-level (calculate-certification-level total-points))
      (current-block block-height)
      (expiry-date (+ current-block CERTIFICATION-VALIDITY-PERIOD))
      (renewal-count (+ (get renewal-count current-cert) u1))
    )
    ;; Check authorization
    (asserts! (is-authorized-assessor tx-sender) ERR-NOT-AUTHORIZED)

    ;; Validate point allocation
    (asserts! (is-valid-point-allocation ea-points we-points mr-points eq-points id-points) ERR-INVALID-INPUT)

    ;; Check minimum points for certification
    (asserts! (>= total-points LEED-CERTIFIED-MIN) ERR-INSUFFICIENT-POINTS)

    ;; Deactivate current certification
    (map-set certifications
      { certification-id: current-cert-id }
      (merge current-cert { is-active: false })
    )

    ;; Create new certification record
    (map-set certifications
      { certification-id: certification-id }
      {
        building-id: building-id,
        certification-level: certification-level,
        total-points: total-points,
        ea-points: ea-points,
        we-points: we-points,
        mr-points: mr-points,
        eq-points: eq-points,
        id-points: id-points,
        assessor: tx-sender,
        certification-date: current-block,
        expiry-date: expiry-date,
        is-active: true,
        renewal-count: renewal-count
      }
    )

    ;; Update building's current certification
    (map-set building-certifications
      { building-id: building-id }
      { current-certification-id: certification-id }
    )

    ;; Add to certification history
    (add-to-certification-history building-id certification-id)

    ;; Update assessor count
    (increment-assessor-count tx-sender)

    ;; Update renewal reminder
    (map-set renewal-reminders
      { building-id: building-id }
      {
        reminder-date: (- expiry-date u26280), ;; 6 months before expiry
        notification-sent: false,
        renewal-required: false
      }
    )

    ;; Increment next certification ID
    (var-set next-certification-id (+ certification-id u1))

    (ok certification-id)
  )
)

;; Revoke certification (only authorized assessors)
(define-public (revoke-certification (certification-id uint))
  (let
    (
      (certification (unwrap! (map-get? certifications { certification-id: certification-id }) ERR-CERTIFICATION-NOT-FOUND))
    )
    ;; Check authorization
    (asserts! (is-authorized-assessor tx-sender) ERR-NOT-AUTHORIZED)

    ;; Deactivate certification
    (map-set certifications
      { certification-id: certification-id }
      (merge certification { is-active: false })
    )

    (ok true)
  )
)

;; Mark renewal reminder as sent
(define-public (mark-renewal-reminder-sent (building-id uint))
  (let
    (
      (reminder (unwrap! (map-get? renewal-reminders { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
    )
    ;; Check authorization
    (asserts! (is-authorized-assessor tx-sender) ERR-NOT-AUTHORIZED)

    (map-set renewal-reminders
      { building-id: building-id }
      (merge reminder { notification-sent: true })
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get certification details
(define-read-only (get-certification (certification-id uint))
  (map-get? certifications { certification-id: certification-id })
)

;; Get current building certification
(define-read-only (get-building-certification (building-id uint))
  (match (map-get? building-certifications { building-id: building-id })
    cert-ref (map-get? certifications { certification-id: (get current-certification-id cert-ref) })
    none
  )
)

;; Get certification history for building
(define-read-only (get-certification-history (building-id uint) (sequence uint))
  (match (map-get? certification-history { building-id: building-id, sequence: sequence })
    history-ref (map-get? certifications { certification-id: (get certification-id history-ref) })
    none
  )
)

;; Get building certification count
(define-read-only (get-building-certification-count (building-id uint))
  (default-to u0 (get count (map-get? building-certification-count { building-id: building-id })))
)

;; Check if certification is expired
(define-read-only (is-certification-expired (certification-id uint))
  (match (map-get? certifications { certification-id: certification-id })
    certification (>= block-height (get expiry-date certification))
    true
  )
)

;; Check if building needs renewal
(define-read-only (needs-renewal (building-id uint))
  (match (map-get? renewal-reminders { building-id: building-id })
    reminder (>= block-height (get reminder-date reminder))
    false
  )
)

;; Get assessor certification count
(define-read-only (get-assessor-certification-count (assessor principal))
  (default-to u0 (get certification-count (map-get? assessor-certifications { assessor: assessor })))
)

;; Check if assessor is authorized
(define-read-only (is-assessor-authorized (assessor principal))
  (is-authorized-assessor assessor)
)

;; Get authorized assessors list
(define-read-only (get-authorized-assessors)
  (var-get authorized-assessors)
)

;; Calculate potential certification level
(define-read-only (calculate-potential-level (total-points uint))
  (calculate-certification-level total-points)
)

;; Get renewal reminder info
(define-read-only (get-renewal-reminder (building-id uint))
  (map-get? renewal-reminders { building-id: building-id })
)

;; Validate point distribution
(define-read-only (validate-points
  (ea-points uint)
  (we-points uint)
  (mr-points uint)
  (eq-points uint)
  (id-points uint)
)
  (is-valid-point-allocation ea-points we-points mr-points eq-points id-points)
)
