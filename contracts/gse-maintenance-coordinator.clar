;; GSE Maintenance Coordinator Smart Contract
;; Manages aviation ground support equipment maintenance, repairs, and reliability tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-data (err u105))

;; Equipment status codes
(define-constant status-operational u1)
(define-constant status-maintenance u2)
(define-constant status-repair u3)
(define-constant status-out-of-service u4)

;; Data Variables
(define-data-var equipment-count uint u0)
(define-data-var maintenance-record-count uint u0)
(define-data-var repair-record-count uint u0)
(define-data-var schedule-count uint u0)

;; Data Maps
(define-map equipment
  { equipment-id: (string-ascii 50) }
  {
    equipment-type: (string-ascii 100),
    manufacture-year: uint,
    manufacturer: (string-ascii 100),
    total-hours: uint,
    status: uint,
    last-maintenance: uint,
    next-maintenance-due: uint,
    registration-date: uint,
    registered-by: principal
  }
)

(define-map maintenance-records
  { record-id: uint }
  {
    equipment-id: (string-ascii 50),
    maintenance-date: uint,
    hours-at-maintenance: uint,
    maintenance-type: (string-ascii 100),
    description: (string-ascii 500),
    technician: principal,
    completion-date: uint
  }
)

(define-map repair-records
  { repair-id: uint }
  {
    equipment-id: (string-ascii 50),
    failure-date: uint,
    failure-description: (string-ascii 500),
    repair-start: uint,
    repair-completion: uint,
    parts-replaced: (string-ascii 500),
    technician: principal,
    cost: uint,
    downtime-hours: uint
  }
)

(define-map maintenance-schedules
  { schedule-id: uint }
  {
    equipment-id: (string-ascii 50),
    interval-hours: uint,
    interval-days: uint,
    maintenance-type: (string-ascii 100),
    last-completed: uint,
    is-active: bool
  }
)

(define-map equipment-reliability
  { equipment-id: (string-ascii 50) }
  {
    total-failures: uint,
    total-downtime: uint,
    total-maintenance-events: uint,
    mtbf: uint,
    availability-percentage: uint
  }
)

(define-map authorized-personnel
  { user: principal }
  { authorized: bool }
)

;; Authorization Functions
(define-public (add-authorized-personnel (user principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-personnel { user: user } { authorized: true }))
  )
)

(define-public (remove-authorized-personnel (user principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-personnel { user: user } { authorized: false }))
  )
)

(define-private (is-authorized (user principal))
  (or
    (is-eq user contract-owner)
    (default-to false (get authorized (map-get? authorized-personnel { user: user })))
  )
)

;; Equipment Management Functions
(define-public (register-equipment 
  (equipment-id (string-ascii 50))
  (equipment-type (string-ascii 100))
  (manufacture-year uint)
  (manufacturer (string-ascii 100)))
  (begin
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? equipment { equipment-id: equipment-id })) err-already-exists)
    (asserts! (> manufacture-year u1900) err-invalid-data)
    
    (map-set equipment
      { equipment-id: equipment-id }
      {
        equipment-type: equipment-type,
        manufacture-year: manufacture-year,
        manufacturer: manufacturer,
        total-hours: u0,
        status: status-operational,
        last-maintenance: u0,
        next-maintenance-due: u0,
        registration-date: block-height,
        registered-by: tx-sender
      }
    )
    
    (map-set equipment-reliability
      { equipment-id: equipment-id }
      {
        total-failures: u0,
        total-downtime: u0,
        total-maintenance-events: u0,
        mtbf: u0,
        availability-percentage: u100
      }
    )
    
    (var-set equipment-count (+ (var-get equipment-count) u1))
    (ok true)
  )
)

(define-public (update-equipment-status
  (equipment-id (string-ascii 50))
  (new-status uint))
  (let
    ((equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found)))
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (<= new-status status-out-of-service) err-invalid-status)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { status: new-status })
    )
    (ok true)
  )
)

(define-public (update-equipment-hours
  (equipment-id (string-ascii 50))
  (hours uint))
  (let
    ((equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found)))
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { total-hours: hours })
    )
    (ok true)
  )
)

;; Maintenance Schedule Functions
(define-public (schedule-maintenance
  (equipment-id (string-ascii 50))
  (interval-hours uint)
  (interval-days uint)
  (maintenance-type (string-ascii 100)))
  (let
    ((schedule-id (+ (var-get schedule-count) u1)))
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? equipment { equipment-id: equipment-id })) err-not-found)
    
    (map-set maintenance-schedules
      { schedule-id: schedule-id }
      {
        equipment-id: equipment-id,
        interval-hours: interval-hours,
        interval-days: interval-days,
        maintenance-type: maintenance-type,
        last-completed: u0,
        is-active: true
      }
    )
    
    (var-set schedule-count schedule-id)
    (ok schedule-id)
  )
)

(define-public (deactivate-schedule (schedule-id uint))
  (let
    ((schedule-data (unwrap! (map-get? maintenance-schedules { schedule-id: schedule-id }) err-not-found)))
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    (map-set maintenance-schedules
      { schedule-id: schedule-id }
      (merge schedule-data { is-active: false })
    )
    (ok true)
  )
)

;; Maintenance Recording Functions
(define-public (record-maintenance
  (equipment-id (string-ascii 50))
  (hours-at-maintenance uint)
  (maintenance-type (string-ascii 100))
  (description (string-ascii 500)))
  (let
    (
      (record-id (+ (var-get maintenance-record-count) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (reliability-data (unwrap! (map-get? equipment-reliability { equipment-id: equipment-id }) err-not-found))
    )
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    (map-set maintenance-records
      { record-id: record-id }
      {
        equipment-id: equipment-id,
        maintenance-date: block-height,
        hours-at-maintenance: hours-at-maintenance,
        maintenance-type: maintenance-type,
        description: description,
        technician: tx-sender,
        completion-date: block-height
      }
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { 
        last-maintenance: block-height,
        status: status-operational
      })
    )
    
    (map-set equipment-reliability
      { equipment-id: equipment-id }
      (merge reliability-data {
        total-maintenance-events: (+ (get total-maintenance-events reliability-data) u1)
      })
    )
    
    (var-set maintenance-record-count record-id)
    (ok record-id)
  )
)

;; Repair Management Functions
(define-public (report-failure
  (equipment-id (string-ascii 50))
  (failure-description (string-ascii 500)))
  (let
    (
      (repair-id (+ (var-get repair-record-count) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    (map-set repair-records
      { repair-id: repair-id }
      {
        equipment-id: equipment-id,
        failure-date: block-height,
        failure-description: failure-description,
        repair-start: u0,
        repair-completion: u0,
        parts-replaced: "",
        technician: tx-sender,
        cost: u0,
        downtime-hours: u0
      }
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { status: status-repair })
    )
    
    (var-set repair-record-count repair-id)
    (ok repair-id)
  )
)

(define-public (complete-repair
  (repair-id uint)
  (parts-replaced (string-ascii 500))
  (cost uint)
  (downtime-hours uint))
  (let
    (
      (repair-data (unwrap! (map-get? repair-records { repair-id: repair-id }) err-not-found))
      (equipment-id (get equipment-id repair-data))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (reliability-data (unwrap! (map-get? equipment-reliability { equipment-id: equipment-id }) err-not-found))
    )
    
    (asserts! (is-authorized tx-sender) err-unauthorized)
    
    (map-set repair-records
      { repair-id: repair-id }
      (merge repair-data {
        repair-start: (if (is-eq (get repair-start repair-data) u0) block-height (get repair-start repair-data)),
        repair-completion: block-height,
        parts-replaced: parts-replaced,
        cost: cost,
        downtime-hours: downtime-hours
      })
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { status: status-operational })
    )
    
    (map-set equipment-reliability
      { equipment-id: equipment-id }
      (merge reliability-data {
        total-failures: (+ (get total-failures reliability-data) u1),
        total-downtime: (+ (get total-downtime reliability-data) downtime-hours)
      })
    )
    
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-equipment-info (equipment-id (string-ascii 50)))
  (ok (map-get? equipment { equipment-id: equipment-id }))
)

(define-read-only (get-maintenance-record (record-id uint))
  (ok (map-get? maintenance-records { record-id: record-id }))
)

(define-read-only (get-repair-record (repair-id uint))
  (ok (map-get? repair-records { repair-id: repair-id }))
)

(define-read-only (get-maintenance-schedule (schedule-id uint))
  (ok (map-get? maintenance-schedules { schedule-id: schedule-id }))
)

(define-read-only (get-equipment-reliability (equipment-id (string-ascii 50)))
  (ok (map-get? equipment-reliability { equipment-id: equipment-id }))
)

(define-read-only (get-equipment-count)
  (ok (var-get equipment-count))
)

(define-read-only (get-maintenance-count)
  (ok (var-get maintenance-record-count))
)

(define-read-only (get-repair-count)
  (ok (var-get repair-record-count))
)

(define-read-only (get-schedule-count)
  (ok (var-get schedule-count))
)

(define-read-only (is-user-authorized (user principal))
  (ok (is-authorized user))
)


;; title: gse-maintenance-coordinator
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

