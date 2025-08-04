;; Service Access Contract
;; Controls access to essential services for refugees and displaced persons

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-SERVICE-NOT-FOUND (err u301))
(define-constant ERR-PROVIDER-NOT-FOUND (err u302))
(define-constant ERR-ACCESS-DENIED (err u303))
(define-constant ERR-INVALID-INPUT (err u304))
(define-constant ERR-SERVICE-EXISTS (err u305))
(define-constant ERR-QUOTA-EXCEEDED (err u306))

;; Service Types
(define-constant SERVICE-HEALTHCARE "healthcare")
(define-constant SERVICE-EDUCATION "education")
(define-constant SERVICE-FINANCIAL "financial")
(define-constant SERVICE-LEGAL "legal")
(define-constant SERVICE-HOUSING "housing")

;; Data Variables
(define-data-var next-service-id uint u1)
(define-data-var next-provider-id uint u1)
(define-data-var next-access-id uint u1)
(define-data-var total-services uint u0)
(define-data-var total-providers uint u0)

;; Data Maps
(define-map services
  { service-id: uint }
  {
    name: (string-ascii 100),
    service-type: (string-ascii 20),
    provider-id: uint,
    description: (string-ascii 300),
    eligibility-requirements: (string-ascii 200),
    max-usage-per-month: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map service-providers
  { provider-id: uint }
  {
    name: (string-ascii 100),
    contact-info: (string-ascii 200),
    authorized-by: principal,
    services-offered: (list 10 (string-ascii 20)),
    is-verified: bool,
    created-at: uint,
    is-active: bool
  }
)

(define-map service-access-requests
  { access-id: uint }
  {
    identity-id: uint,
    service-id: uint,
    requester: principal,
    request-type: (string-ascii 50),
    status: (string-ascii 20),
    requested-at: uint,
    approved-at: (optional uint),
    approved-by: (optional principal),
    notes: (string-ascii 300)
  }
)

(define-map user-service-usage
  { identity-id: uint, service-id: uint, month: uint }
  { usage-count: uint }
)

(define-map service-access-log
  { identity-id: uint, service-id: uint, access-id: uint }
  {
    access-time: uint,
    duration: uint,
    outcome: (string-ascii 50),
    notes: (string-ascii 200)
  }
)

;; Authorization Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-provider-authorized (provider-id uint))
  (match (map-get? service-providers { provider-id: provider-id })
    provider-info (is-eq tx-sender (get authorized-by provider-info))
    false
  )
)

;; Validation Functions
(define-private (is-valid-service-type (service-type (string-ascii 20)))
  (or
    (is-eq service-type SERVICE-HEALTHCARE)
    (or
      (is-eq service-type SERVICE-EDUCATION)
      (or
        (is-eq service-type SERVICE-FINANCIAL)
        (or
          (is-eq service-type SERVICE-LEGAL)
          (is-eq service-type SERVICE-HOUSING)
        )
      )
    )
  )
)

(define-private (is-valid-string (str (string-ascii 300)))
  (> (len str) u0)
)

(define-private (get-current-month)
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (/ current-time u2592000)
  )
)

;; Core Functions
(define-public (register-service-provider (name (string-ascii 100)) (contact-info (string-ascii 200)) (services-offered (list 10 (string-ascii 20))))
  (let
    (
      (provider-id (var-get next-provider-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-valid-string name) ERR-INVALID-INPUT)
    (asserts! (is-valid-string contact-info) ERR-INVALID-INPUT)

    (map-set service-providers
      { provider-id: provider-id }
      {
        name: name,
        contact-info: contact-info,
        authorized-by: tx-sender,
        services-offered: services-offered,
        is-verified: false,
        created-at: current-time,
        is-active: true
      }
    )

    (var-set next-provider-id (+ provider-id u1))
    (var-set total-providers (+ (var-get total-providers) u1))

    (ok provider-id)
  )
)

(define-public (verify-provider (provider-id uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

    (match (map-get? service-providers { provider-id: provider-id })
      provider-info
      (begin
        (map-set service-providers
          { provider-id: provider-id }
          (merge provider-info { is-verified: true })
        )
        (ok true)
      )
      ERR-PROVIDER-NOT-FOUND
    )
  )
)

(define-public (create-service (name (string-ascii 100)) (service-type (string-ascii 20)) (provider-id uint) (description (string-ascii 300)) (eligibility-requirements (string-ascii 200)) (max-usage-per-month uint))
  (let
    (
      (service-id (var-get next-service-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-provider-authorized provider-id) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-string name) ERR-INVALID-INPUT)
    (asserts! (is-valid-service-type service-type) ERR-INVALID-INPUT)
    (asserts! (is-valid-string description) ERR-INVALID-INPUT)
    (asserts! (> max-usage-per-month u0) ERR-INVALID-INPUT)

    (map-set services
      { service-id: service-id }
      {
        name: name,
        service-type: service-type,
        provider-id: provider-id,
        description: description,
        eligibility-requirements: eligibility-requirements,
        max-usage-per-month: max-usage-per-month,
        is-active: true,
        created-at: current-time
      }
    )

    (var-set next-service-id (+ service-id u1))
    (var-set total-services (+ (var-get total-services) u1))

    (ok service-id)
  )
)

(define-public (request-service-access (identity-id uint) (service-id uint) (request-type (string-ascii 50)) (notes (string-ascii 300)))
  (let
    (
      (access-id (var-get next-access-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (current-month (get-current-month))
    )
    (asserts! (is-some (map-get? services { service-id: service-id })) ERR-SERVICE-NOT-FOUND)
    (asserts! (is-valid-string request-type) ERR-INVALID-INPUT)

    (let
      (
        (current-usage (default-to u0 (get usage-count (map-get? user-service-usage { identity-id: identity-id, service-id: service-id, month: current-month }))))
        (service-info (unwrap-panic (map-get? services { service-id: service-id })))
        (max-usage (get max-usage-per-month service-info))
      )
      (asserts! (< current-usage max-usage) ERR-QUOTA-EXCEEDED)

      (map-set service-access-requests
        { access-id: access-id }
        {
          identity-id: identity-id,
          service-id: service-id,
          requester: tx-sender,
          request-type: request-type,
          status: "pending",
          requested-at: current-time,
          approved-at: none,
          approved-by: none,
          notes: notes
        }
      )

      (var-set next-access-id (+ access-id u1))

      (ok access-id)
    )
  )
)

(define-public (approve-service-access (access-id uint))
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (match (map-get? service-access-requests { access-id: access-id })
      request-info
      (let
        (
          (service-id (get service-id request-info))
        )
        (match (map-get? services { service-id: service-id })
          service-info
          (begin
            (asserts! (is-provider-authorized (get provider-id service-info)) ERR-NOT-AUTHORIZED)

            (map-set service-access-requests
              { access-id: access-id }
              (merge request-info {
                status: "approved",
                approved-at: (some current-time),
                approved-by: (some tx-sender)
              })
            )

            (ok true)
          )
          ERR-SERVICE-NOT-FOUND
        )
      )
      ERR-ACCESS-DENIED
    )
  )
)

(define-public (log-service-usage (identity-id uint) (service-id uint) (access-id uint) (duration uint) (outcome (string-ascii 50)) (notes (string-ascii 200)))
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (current-month (get-current-month))
    )
    (match (map-get? services { service-id: service-id })
      service-info
      (begin
        (asserts! (is-provider-authorized (get provider-id service-info)) ERR-NOT-AUTHORIZED)

        (map-set service-access-log
          { identity-id: identity-id, service-id: service-id, access-id: access-id }
          {
            access-time: current-time,
            duration: duration,
            outcome: outcome,
            notes: notes
          }
        )

        (let
          (
            (current-usage (default-to u0 (get usage-count (map-get? user-service-usage { identity-id: identity-id, service-id: service-id, month: current-month }))))
          )
          (map-set user-service-usage
            { identity-id: identity-id, service-id: service-id, month: current-month }
            { usage-count: (+ current-usage u1) }
          )
        )

        (ok true)
      )
      ERR-SERVICE-NOT-FOUND
    )
  )
)

;; Read-only Functions
(define-read-only (get-service (service-id uint))
  (map-get? services { service-id: service-id })
)

(define-read-only (get-service-provider (provider-id uint))
  (map-get? service-providers { provider-id: provider-id })
)

(define-read-only (get-access-request (access-id uint))
  (map-get? service-access-requests { access-id: access-id })
)

(define-read-only (get-service-usage (identity-id uint) (service-id uint) (month uint))
  (default-to u0 (get usage-count (map-get? user-service-usage { identity-id: identity-id, service-id: service-id, month: month })))
)

(define-read-only (get-usage-log (identity-id uint) (service-id uint) (access-id uint))
  (map-get? service-access-log { identity-id: identity-id, service-id: service-id, access-id: access-id })
)

(define-read-only (is-service-active (service-id uint))
  (match (map-get? services { service-id: service-id })
    service-info (get is-active service-info)
    false
  )
)

(define-read-only (is-provider-verified (provider-id uint))
  (match (map-get? service-providers { provider-id: provider-id })
    provider-info (get is-verified provider-info)
    false
  )
)

(define-read-only (get-total-services)
  (var-get total-services)
)

(define-read-only (get-total-providers)
  (var-get total-providers)
)
