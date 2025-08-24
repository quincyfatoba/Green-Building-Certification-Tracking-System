;; Green Building Registry Contract
;; Manages building profiles, ownership, and basic certification information

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-BUILDING-NOT-FOUND (err u101))
(define-constant ERR-BUILDING-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-NOT-BUILDING-OWNER (err u104))

;; Data Variables
(define-data-var next-building-id uint u1)

;; Data Maps
(define-map buildings
  { building-id: uint }
  {
    owner: principal,
    address: (string-ascii 200),
    building-type: (string-ascii 50),
    square-footage: uint,
    construction-year: uint,
    certification-level: (string-ascii 20),
    certification-expiry: uint,
    is-active: bool,
    created-at: uint,
    updated-at: uint
  }
)

(define-map building-owners
  { owner: principal }
  { building-count: uint }
)

(define-map building-addresses
  { address: (string-ascii 200) }
  { building-id: uint }
)

;; Private Functions
(define-private (is-valid-building-type (building-type (string-ascii 50)))
  (or
    (is-eq building-type "Residential")
    (is-eq building-type "Commercial Office")
    (is-eq building-type "Industrial")
    (is-eq building-type "Mixed Use")
    (is-eq building-type "Educational")
    (is-eq building-type "Healthcare")
    (is-eq building-type "Retail")
    (is-eq building-type "Hospitality")
  )
)

(define-private (is-valid-certification-level (level (string-ascii 20)))
  (or
    (is-eq level "None")
    (is-eq level "Certified")
    (is-eq level "Silver")
    (is-eq level "Gold")
    (is-eq level "Platinum")
  )
)

(define-private (increment-owner-building-count (owner principal))
  (let ((current-count (default-to u0 (get building-count (map-get? building-owners { owner: owner })))))
    (map-set building-owners
      { owner: owner }
      { building-count: (+ current-count u1) }
    )
  )
)

(define-private (decrement-owner-building-count (owner principal))
  (let ((current-count (default-to u0 (get building-count (map-get? building-owners { owner: owner })))))
    (if (> current-count u0)
      (map-set building-owners
        { owner: owner }
        { building-count: (- current-count u1) }
      )
      true
    )
  )
)

;; Public Functions

;; Register a new building
(define-public (register-building
  (address (string-ascii 200))
  (building-type (string-ascii 50))
  (square-footage uint)
  (construction-year uint)
)
  (let
    (
      (building-id (var-get next-building-id))
      (current-block-height block-height)
    )
    ;; Validate inputs
    (asserts! (> (len address) u0) ERR-INVALID-INPUT)
    (asserts! (is-valid-building-type building-type) ERR-INVALID-INPUT)
    (asserts! (> square-footage u0) ERR-INVALID-INPUT)
    (asserts! (and (>= construction-year u1900) (<= construction-year u2030)) ERR-INVALID-INPUT)

    ;; Check if address already exists
    (asserts! (is-none (map-get? building-addresses { address: address })) ERR-BUILDING-ALREADY-EXISTS)

    ;; Create building record
    (map-set buildings
      { building-id: building-id }
      {
        owner: tx-sender,
        address: address,
        building-type: building-type,
        square-footage: square-footage,
        construction-year: construction-year,
        certification-level: "None",
        certification-expiry: u0,
        is-active: true,
        created-at: current-block-height,
        updated-at: current-block-height
      }
    )

    ;; Map address to building ID
    (map-set building-addresses
      { address: address }
      { building-id: building-id }
    )

    ;; Update owner building count
    (increment-owner-building-count tx-sender)

    ;; Increment next building ID
    (var-set next-building-id (+ building-id u1))

    (ok building-id)
  )
)

;; Update building information
(define-public (update-building-info
  (building-id uint)
  (address (string-ascii 200))
  (building-type (string-ascii 50))
  (square-footage uint)
)
  (let
    (
      (building-data (unwrap! (map-get? buildings { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
      (current-address (get address building-data))
    )
    ;; Check ownership
    (asserts! (is-eq tx-sender (get owner building-data)) ERR-NOT-BUILDING-OWNER)

    ;; Validate inputs
    (asserts! (> (len address) u0) ERR-INVALID-INPUT)
    (asserts! (is-valid-building-type building-type) ERR-INVALID-INPUT)
    (asserts! (> square-footage u0) ERR-INVALID-INPUT)

    ;; If address is changing, update address mapping
    (if (not (is-eq address current-address))
      (begin
        ;; Remove old address mapping
        (map-delete building-addresses { address: current-address })
        ;; Check if new address already exists
        (asserts! (is-none (map-get? building-addresses { address: address })) ERR-BUILDING-ALREADY-EXISTS)
        ;; Add new address mapping
        (map-set building-addresses { address: address } { building-id: building-id })
      )
      true
    )

    ;; Update building record
    (map-set buildings
      { building-id: building-id }
      (merge building-data {
        address: address,
        building-type: building-type,
        square-footage: square-footage,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Update certification level
(define-public (update-certification
  (building-id uint)
  (certification-level (string-ascii 20))
  (certification-expiry uint)
)
  (let
    (
      (building-data (unwrap! (map-get? buildings { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
    )
    ;; Check ownership or contract authorization
    (asserts! (or
      (is-eq tx-sender (get owner building-data))
      (is-eq tx-sender CONTRACT-OWNER)
    ) ERR-NOT-AUTHORIZED)

    ;; Validate certification level
    (asserts! (is-valid-certification-level certification-level) ERR-INVALID-INPUT)

    ;; If certification level is not "None", expiry must be in the future
    (if (not (is-eq certification-level "None"))
      (asserts! (> certification-expiry block-height) ERR-INVALID-INPUT)
      true
    )

    ;; Update building record
    (map-set buildings
      { building-id: building-id }
      (merge building-data {
        certification-level: certification-level,
        certification-expiry: certification-expiry,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Transfer building ownership
(define-public (transfer-ownership
  (building-id uint)
  (new-owner principal)
)
  (let
    (
      (building-data (unwrap! (map-get? buildings { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
      (current-owner (get owner building-data))
    )
    ;; Check ownership
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-BUILDING-OWNER)

    ;; Update building record
    (map-set buildings
      { building-id: building-id }
      (merge building-data {
        owner: new-owner,
        updated-at: block-height
      })
    )

    ;; Update owner building counts
    (decrement-owner-building-count current-owner)
    (increment-owner-building-count new-owner)

    (ok true)
  )
)

;; Deactivate building
(define-public (deactivate-building (building-id uint))
  (let
    (
      (building-data (unwrap! (map-get? buildings { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
    )
    ;; Check ownership
    (asserts! (is-eq tx-sender (get owner building-data)) ERR-NOT-BUILDING-OWNER)

    ;; Update building record
    (map-set buildings
      { building-id: building-id }
      (merge building-data {
        is-active: false,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Reactivate building
(define-public (reactivate-building (building-id uint))
  (let
    (
      (building-data (unwrap! (map-get? buildings { building-id: building-id }) ERR-BUILDING-NOT-FOUND))
    )
    ;; Check ownership
    (asserts! (is-eq tx-sender (get owner building-data)) ERR-NOT-BUILDING-OWNER)

    ;; Update building record
    (map-set buildings
      { building-id: building-id }
      (merge building-data {
        is-active: true,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get building information
(define-read-only (get-building (building-id uint))
  (map-get? buildings { building-id: building-id })
)

;; Get building by address
(define-read-only (get-building-by-address (address (string-ascii 200)))
  (match (map-get? building-addresses { address: address })
    building-ref (map-get? buildings { building-id: (get building-id building-ref) })
    none
  )
)

;; Get building owner
(define-read-only (get-building-owner (building-id uint))
  (match (map-get? buildings { building-id: building-id })
    building-data (some (get owner building-data))
    none
  )
)

;; Get owner building count
(define-read-only (get-owner-building-count (owner principal))
  (default-to u0 (get building-count (map-get? building-owners { owner: owner })))
)

;; Check if building is active
(define-read-only (is-building-active (building-id uint))
  (match (map-get? buildings { building-id: building-id })
    building-data (get is-active building-data)
    false
  )
)

;; Check if certification is expired
(define-read-only (is-certification-expired (building-id uint))
  (match (map-get? buildings { building-id: building-id })
    building-data
      (let ((expiry (get certification-expiry building-data)))
        (and (> expiry u0) (<= expiry block-height))
      )
    true
  )
)

;; Get next building ID
(define-read-only (get-next-building-id)
  (var-get next-building-id)
)

;; Check if address exists
(define-read-only (address-exists (address (string-ascii 200)))
  (is-some (map-get? building-addresses { address: address }))
)
