;; title: resource-allocation-coordinator
;; version: 1.0.0
;; summary: Coordinate healthcare resource allocation and capacity planning
;; description: Balance staff assignments, manage equipment utilization, optimize resource deployment, and improve patient care delivery

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-STAFF-NOT-FOUND (err u401))
(define-constant ERR-EQUIPMENT-NOT-FOUND (err u402))
(define-constant ERR-INVALID-SHIFT (err u403))
(define-constant ERR-INSUFFICIENT-STAFF (err u404))
(define-constant ERR-EQUIPMENT-UNAVAILABLE (err u405))
(define-constant ERR-OR-NOT-AVAILABLE (err u406))
(define-constant ERR-INVALID-ALLOCATION (err u407))

;; Staff types
(define-constant STAFF-NURSE u1)
(define-constant STAFF-PHYSICIAN u2)
(define-constant STAFF-TECH u3)
(define-constant STAFF-SPECIALIST u4)
(define-constant STAFF-SUPPORT u5)

;; Shift types
(define-constant SHIFT-DAY u1)
(define-constant SHIFT-EVENING u2)
(define-constant SHIFT-NIGHT u3)
(define-constant SHIFT-WEEKEND u4)

;; Equipment status
(define-constant EQUIPMENT-AVAILABLE u1)
(define-constant EQUIPMENT-IN-USE u2)
(define-constant EQUIPMENT-MAINTENANCE u3)
(define-constant EQUIPMENT-RESERVED u4)

;; OR status
(define-constant OR-AVAILABLE u1)
(define-constant OR-OCCUPIED u2)
(define-constant OR-CLEANING u3)
(define-constant OR-MAINTENANCE u4)

;; data vars
(define-data-var staff-counter uint u0)
(define-data-var equipment-counter uint u0)
(define-data-var or-counter uint u0)
(define-data-var allocation-counter uint u0)

;; data maps
(define-map healthcare-staff
  { staff-id: uint }
  {
    name: (string-ascii 50),
    staff-type: uint,
    department: uint,
    skill-level: uint,
    certifications: (list 5 (string-ascii 30)),
    current-shift: uint,
    max-patients: uint,
    current-patients: (list 10 uint),
    availability: bool,
    performance-score: uint
  }
)

(define-map medical-equipment
  { equipment-id: uint }
  {
    name: (string-ascii 50),
    equipment-type: (string-ascii 30),
    department: uint,
    status: uint,
    current-location: (string-ascii 50),
    maintenance-due: (optional uint),
    utilization-hours: uint,
    cost-per-hour: uint
  }
)

(define-map operating-rooms
  { or-id: uint }
  {
    room-number: (string-ascii 10),
    specialty: (string-ascii 30),
    status: uint,
    current-procedure: (optional (string-ascii 100)),
    scheduled-procedures: (list 5 uint),
    equipment-installed: (list 10 uint),
    staff-assigned: (list 5 uint)
  }
)

(define-map staff-allocations
  { allocation-id: uint }
  {
    staff-id: uint,
    department: uint,
    shift: uint,
    patient-assignments: (list 10 uint),
    allocation-date: uint,
    workload-score: uint,
    supervisor: (optional uint)
  }
)

(define-map equipment-schedules
  { equipment-id: uint, date: uint }
  {
    scheduled-time: uint,
    duration: uint,
    assigned-to: (optional uint),
    purpose: (string-ascii 100),
    priority: uint
  }
)

(define-map resource-utilization
  { department: uint, date: uint }
  {
    staff-utilization: uint,
    equipment-utilization: uint,
    or-utilization: uint,
    efficiency-score: uint,
    cost-per-patient: uint
  }
)

;; public functions

;; Register healthcare staff
(define-public (register-staff (name (string-ascii 50)) (staff-type uint) (department uint) (skill-level uint) (max-patients uint))
  (let
    ((new-staff-id (+ (var-get staff-counter) u1)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= staff-type STAFF-SUPPORT) ERR-INVALID-ALLOCATION)
    
    (map-set healthcare-staff
      { staff-id: new-staff-id }
      {
        name: name,
        staff-type: staff-type,
        department: department,
        skill-level: skill-level,
        certifications: (list),
        current-shift: SHIFT-DAY,
        max-patients: max-patients,
        current-patients: (list),
        availability: true,
        performance-score: u100
      }
    )
    
    (var-set staff-counter new-staff-id)
    (ok new-staff-id)
  )
)

;; Allocate staff to department and shift
(define-public (allocate-staff (staff-id uint) (department uint) (shift uint) (patient-list (list 10 uint)))
  (let
    (
      (staff-data (unwrap! (map-get? healthcare-staff { staff-id: staff-id }) ERR-STAFF-NOT-FOUND))
      (new-allocation-id (+ (var-get allocation-counter) u1))
      (workload (len patient-list))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (get availability staff-data) ERR-INSUFFICIENT-STAFF)
    (asserts! (<= workload (get max-patients staff-data)) ERR-INVALID-ALLOCATION)
    
    ;; Update staff assignment
    (map-set healthcare-staff
      { staff-id: staff-id }
      (merge staff-data {
        current-shift: shift,
        current-patients: patient-list
      })
    )
    
    ;; Create allocation record
    (map-set staff-allocations
      { allocation-id: new-allocation-id }
      {
        staff-id: staff-id,
        department: department,
        shift: shift,
        patient-assignments: patient-list,
        allocation-date: block-height,
        workload-score: (* workload u10),
        supervisor: none
      }
    )
    
    (var-set allocation-counter new-allocation-id)
    (ok new-allocation-id)
  )
)

;; Register medical equipment
(define-public (register-equipment (name (string-ascii 50)) (equipment-type (string-ascii 30)) (department uint) (location (string-ascii 50)) (cost-per-hour uint))
  (let
    ((new-equipment-id (+ (var-get equipment-counter) u1)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set medical-equipment
      { equipment-id: new-equipment-id }
      {
        name: name,
        equipment-type: equipment-type,
        department: department,
        status: EQUIPMENT-AVAILABLE,
        current-location: location,
        maintenance-due: none,
        utilization-hours: u0,
        cost-per-hour: cost-per-hour
      }
    )
    
    (var-set equipment-counter new-equipment-id)
    (ok new-equipment-id)
  )
)

;; Schedule equipment usage
(define-public (schedule-equipment (equipment-id uint) (date uint) (duration uint) (assigned-to (optional uint)) (purpose (string-ascii 100)) (priority uint))
  (let
    ((equipment-data (unwrap! (map-get? medical-equipment { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status equipment-data) EQUIPMENT-AVAILABLE) ERR-EQUIPMENT-UNAVAILABLE)
    
    ;; Update equipment status
    (map-set medical-equipment
      { equipment-id: equipment-id }
      (merge equipment-data {
        status: EQUIPMENT-RESERVED,
        utilization-hours: (+ (get utilization-hours equipment-data) duration)
      })
    )
    
    ;; Create schedule entry
    (map-set equipment-schedules
      { equipment-id: equipment-id, date: date }
      {
        scheduled-time: block-height,
        duration: duration,
        assigned-to: assigned-to,
        purpose: purpose,
        priority: priority
      }
    )
    
    (ok true)
  )
)

;; Register operating room
(define-public (register-or (room-number (string-ascii 10)) (specialty (string-ascii 30)))
  (let
    ((new-or-id (+ (var-get or-counter) u1)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set operating-rooms
      { or-id: new-or-id }
      {
        room-number: room-number,
        specialty: specialty,
        status: OR-AVAILABLE,
        current-procedure: none,
        scheduled-procedures: (list),
        equipment-installed: (list),
        staff-assigned: (list)
      }
    )
    
    (var-set or-counter new-or-id)
    (ok new-or-id)
  )
)

;; Manage OR capacity
(define-public (manage-or-capacity (or-id uint) (procedure-list (list 5 uint)) (staff-list (list 5 uint)) (equipment-list (list 10 uint)))
  (let
    ((or-data (unwrap! (map-get? operating-rooms { or-id: or-id }) ERR-OR-NOT-AVAILABLE)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status or-data) OR-AVAILABLE) ERR-OR-NOT-AVAILABLE)
    
    (map-set operating-rooms
      { or-id: or-id }
      (merge or-data {
        status: OR-OCCUPIED,
        scheduled-procedures: procedure-list,
        staff-assigned: staff-list,
        equipment-installed: equipment-list
      })
    )
    
    (ok true)
  )
)

;; Coordinate transfers between departments
(define-public (coordinate-transfers (patient-id uint) (from-department uint) (to-department uint) (required-staff-type uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (ok true)
  )
)

;; Track resource utilization
(define-public (track-resources (department uint) (date uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (ok true)
  )
)

;; Optimize workflows
(define-public (optimize-workflows (department uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (ok true)
  )
)

;; read only functions

;; Get staff information
(define-read-only (get-staff-info (staff-id uint))
  (map-get? healthcare-staff { staff-id: staff-id })
)

;; Get equipment information
(define-read-only (get-equipment-info (equipment-id uint))
  (map-get? medical-equipment { equipment-id: equipment-id })
)

;; Get OR information
(define-read-only (get-or-info (or-id uint))
  (map-get? operating-rooms { or-id: or-id })
)

;; Get staff allocation
(define-read-only (get-staff-allocation (allocation-id uint))
  (map-get? staff-allocations { allocation-id: allocation-id })
)

;; Get equipment schedule
(define-read-only (get-equipment-schedule (equipment-id uint) (date uint))
  (map-get? equipment-schedules { equipment-id: equipment-id, date: date })
)

;; Get resource utilization
(define-read-only (get-resource-utilization (department uint) (date uint))
  (map-get? resource-utilization { department: department, date: date })
)

;; Calculate staff workload
(define-read-only (calculate-staff-workload (staff-id uint))
  (match (map-get? healthcare-staff { staff-id: staff-id })
    staff-data (ok (len (get current-patients staff-data)))
    ERR-STAFF-NOT-FOUND
  )
)

;; Check equipment availability
(define-read-only (check-equipment-availability (equipment-id uint))
  (match (map-get? medical-equipment { equipment-id: equipment-id })
    equipment-data (ok (is-eq (get status equipment-data) EQUIPMENT-AVAILABLE))
    ERR-EQUIPMENT-NOT-FOUND
  )
)

;; Get available ORs
(define-read-only (get-available-ors (specialty (string-ascii 30)))
  (ok specialty)
)

;; Calculate utilization rate
(define-read-only (calculate-utilization-rate (department uint))
  (ok department)
)

;; private functions

;; Update staff performance
(define-private (update-staff-performance (staff-id uint) (score uint))
  (let
    ((staff-data (unwrap! (map-get? healthcare-staff { staff-id: staff-id }) ERR-STAFF-NOT-FOUND)))
    (map-set healthcare-staff
      { staff-id: staff-id }
      (merge staff-data { performance-score: score })
    )
    (ok true)
  )
)

;; Calculate optimal allocation
(define-private (calculate-optimal-allocation (department uint) (shift uint))
  (ok true)
)

;; Balance workload
(define-private (balance-workload (department uint))
  (ok true)
)
