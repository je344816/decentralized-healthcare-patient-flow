;; title: patient-flow-optimizer
;; version: 1.0.0
;; summary: Optimize hospital patient flow and capacity management
;; description: Coordinate admissions and discharges, manage bed allocation, track patient movement, and maximize hospital efficiency

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u300))
(define-constant ERR-PATIENT-NOT-FOUND (err u301))
(define-constant ERR-BED-NOT-FOUND (err u302))
(define-constant ERR-BED-OCCUPIED (err u303))
(define-constant ERR-INVALID-STATUS (err u304))
(define-constant ERR-INVALID-ACUITY (err u305))
(define-constant ERR-DEPARTMENT-NOT-FOUND (err u306))
(define-constant ERR-TRANSFER-NOT-ALLOWED (err u307))

;; Patient status constants
(define-constant PATIENT-STATUS-ADMITTED u1)
(define-constant PATIENT-STATUS-IN-TREATMENT u2)
(define-constant PATIENT-STATUS-READY-FOR-TRANSFER u3)
(define-constant PATIENT-STATUS-READY-FOR-DISCHARGE u4)
(define-constant PATIENT-STATUS-DISCHARGED u5)

;; Bed status constants
(define-constant BED-STATUS-AVAILABLE u1)
(define-constant BED-STATUS-OCCUPIED u2)
(define-constant BED-STATUS-CLEANING u3)
(define-constant BED-STATUS-MAINTENANCE u4)
(define-constant BED-STATUS-BLOCKED u5)

;; Patient acuity levels
(define-constant ACUITY-LOW u1)
(define-constant ACUITY-MEDIUM u2)
(define-constant ACUITY-HIGH u3)
(define-constant ACUITY-CRITICAL u4)
(define-constant ACUITY-ICU u5)

;; Department types
(define-constant DEPT-EMERGENCY u1)
(define-constant DEPT-MEDICAL u2)
(define-constant DEPT-SURGICAL u3)
(define-constant DEPT-ICU u4)
(define-constant DEPT-PEDIATRIC u5)
(define-constant DEPT-OBSTETRICS u6)

;; data vars
(define-data-var patient-counter uint u0)
(define-data-var bed-counter uint u0)
(define-data-var admission-counter uint u0)
(define-data-var transfer-counter uint u0)

;; data maps
(define-map patients
  { patient-id: uint }
  {
    medical-record-number: (string-ascii 50),
    current-bed-id: (optional uint),
    current-department: uint,
    acuity-level: uint,
    admission-date: uint,
    estimated-length-of-stay: uint,
    actual-length-of-stay: (optional uint),
    status: uint,
    discharge-ready: bool,
    care-team: (list 5 principal),
    allergies: (optional (string-ascii 200)),
    diagnosis: (optional (string-ascii 200))
  }
)

(define-map beds
  { bed-id: uint }
  {
    bed-number: (string-ascii 10),
    department: uint,
    bed-type: (string-ascii 20),
    status: uint,
    current-patient-id: (optional uint),
    last-occupied: (optional uint),
    cleaning-required: bool,
    isolation-required: bool,
    equipment-attached: (list 5 (string-ascii 50))
  }
)

(define-map departments
  { department-id: uint }
  {
    name: (string-ascii 50),
    total-beds: uint,
    available-beds: uint,
    occupied-beds: uint,
    target-occupancy: uint,
    average-length-of-stay: uint,
    staff-capacity: uint,
    specialties: (list 5 (string-ascii 30))
  }
)

(define-map patient-transfers
  { transfer-id: uint }
  {
    patient-id: uint,
    from-bed: uint,
    to-bed: uint,
    from-department: uint,
    to-department: uint,
    transfer-date: uint,
    reason: (string-ascii 200),
    approved-by: principal,
    status: uint
  }
)

(define-map admission-records
  { admission-id: uint }
  {
    patient-id: uint,
    admission-source: (string-ascii 50),
    admission-type: (string-ascii 30),
    triage-score: uint,
    presenting-complaint: (string-ascii 200),
    assigned-bed: uint,
    admitting-physician: principal,
    admission-timestamp: uint
  }
)

(define-map discharge-planning
  { patient-id: uint }
  {
    target-discharge-date: (optional uint),
    discharge-destination: (optional (string-ascii 100)),
    discharge-criteria-met: bool,
    barriers-to-discharge: (optional (string-ascii 200)),
    discharge-coordinator: (optional principal),
    post-acute-care-arranged: bool
  }
)

(define-map capacity-metrics
  { department-id: uint, date: uint }
  {
    total-admissions: uint,
    total-discharges: uint,
    average-occupancy: uint,
    peak-occupancy: uint,
    bed-turnover-time: uint,
    patient-satisfaction: uint
  }
)

;; public functions

;; Admit patient to hospital
(define-public (admit-patient (medical-record-number (string-ascii 50)) (department uint) (acuity-level uint) (estimated-los uint) (admission-source (string-ascii 50)) (triage-score uint) (presenting-complaint (string-ascii 200)))
  (let
    (
      (new-patient-id (+ (var-get patient-counter) u1))
      (new-admission-id (+ (var-get admission-counter) u1))
      (available-bed-result (find-available-bed department acuity-level))
      (available-bed (unwrap! available-bed-result ERR-BED-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= acuity-level ACUITY-ICU) ERR-INVALID-ACUITY)
    (asserts! (is-some available-bed) ERR-BED-NOT-FOUND)
    
    ;; Create patient record
    (map-set patients
      { patient-id: new-patient-id }
      {
        medical-record-number: medical-record-number,
        current-bed-id: available-bed,
        current-department: department,
        acuity-level: acuity-level,
        admission-date: block-height,
        estimated-length-of-stay: estimated-los,
        actual-length-of-stay: none,
        status: PATIENT-STATUS-ADMITTED,
        discharge-ready: false,
        care-team: (list),
        allergies: none,
        diagnosis: none
      }
    )
    
    ;; Create admission record
    (map-set admission-records
      { admission-id: new-admission-id }
      {
        patient-id: new-patient-id,
        admission-source: admission-source,
        admission-type: "Inpatient",
        triage-score: triage-score,
        presenting-complaint: presenting-complaint,
        assigned-bed: (unwrap-panic available-bed),
        admitting-physician: tx-sender,
        admission-timestamp: block-height
      }
    )
    
    ;; Update bed status
    (try! (occupy-bed (unwrap-panic available-bed) new-patient-id))
    
    ;; Update counters
    (var-set patient-counter new-patient-id)
    (var-set admission-counter new-admission-id)
    
    (ok new-patient-id)
  )
)

;; Assign bed to patient
(define-public (assign-bed (patient-id uint) (bed-id uint))
  (let
    (
      (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (bed-data (unwrap! (map-get? beds { bed-id: bed-id }) ERR-BED-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status bed-data) BED-STATUS-AVAILABLE) ERR-BED-OCCUPIED)
    (asserts! (is-none (get current-patient-id bed-data)) ERR-BED-OCCUPIED)
    
    ;; Update patient bed assignment
    (map-set patients
      { patient-id: patient-id }
      (merge patient-data {
        current-bed-id: (some bed-id),
        current-department: (get department bed-data)
      })
    )
    
    ;; Update bed occupancy
    (map-set beds
      { bed-id: bed-id }
      (merge bed-data {
        status: BED-STATUS-OCCUPIED,
        current-patient-id: (some patient-id),
        last-occupied: (some block-height)
      })
    )
    
    (ok true)
  )
)

;; Transfer patient between departments
(define-public (transfer-patient (patient-id uint) (to-department uint) (reason (string-ascii 200)))
  (let
    (
      (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (current-bed-id (unwrap! (get current-bed-id patient-data) ERR-BED-NOT-FOUND))
      (new-bed-result (find-available-bed to-department (get acuity-level patient-data)))
      (new-bed-id (unwrap! (unwrap! new-bed-result ERR-BED-NOT-FOUND) ERR-BED-NOT-FOUND))
      (new-transfer-id (+ (var-get transfer-counter) u1))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq (get current-department patient-data) to-department)) ERR-TRANSFER-NOT-ALLOWED)
    
    ;; Create transfer record
    (map-set patient-transfers
      { transfer-id: new-transfer-id }
      {
        patient-id: patient-id,
        from-bed: current-bed-id,
        to-bed: new-bed-id,
        from-department: (get current-department patient-data),
        to-department: to-department,
        transfer-date: block-height,
        reason: reason,
        approved-by: tx-sender,
        status: u1
      }
    )
    
    ;; Free current bed
    (try! (free-bed current-bed-id))
    
    ;; Assign new bed
    (try! (assign-bed patient-id new-bed-id))
    
    ;; Update patient status
    (map-set patients
      { patient-id: patient-id }
      (merge patient-data {
        status: PATIENT-STATUS-IN-TREATMENT,
        current-department: to-department
      })
    )
    
    (var-set transfer-counter new-transfer-id)
    (ok new-transfer-id)
  )
)

;; Discharge patient
(define-public (discharge-patient (patient-id uint) (discharge-destination (string-ascii 100)))
  (let
    (
      (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (current-bed-id (unwrap! (get current-bed-id patient-data) ERR-BED-NOT-FOUND))
      (los (- block-height (get admission-date patient-data)))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (get discharge-ready patient-data) ERR-INVALID-STATUS)
    
    ;; Update patient status
    (map-set patients
      { patient-id: patient-id }
      (merge patient-data {
        status: PATIENT-STATUS-DISCHARGED,
        actual-length-of-stay: (some los),
        current-bed-id: none
      })
    )
    
    ;; Free the bed
    (try! (free-bed current-bed-id))
    
    ;; Update discharge planning
    (map-set discharge-planning
      { patient-id: patient-id }
      {
        target-discharge-date: (some block-height),
        discharge-destination: (some discharge-destination),
        discharge-criteria-met: true,
        barriers-to-discharge: none,
        discharge-coordinator: (some tx-sender),
        post-acute-care-arranged: true
      }
    )
    
    (ok true)
  )
)

;; Update patient status
(define-public (update-patient-status (patient-id uint) (new-status uint) (discharge-ready bool))
  (let
    ((patient-data (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= new-status PATIENT-STATUS-DISCHARGED) ERR-INVALID-STATUS)
    
    (map-set patients
      { patient-id: patient-id }
      (merge patient-data {
        status: new-status,
        discharge-ready: discharge-ready
      })
    )
    (ok true)
  )
)

;; Register a bed
(define-public (register-bed (bed-number (string-ascii 10)) (department uint) (bed-type (string-ascii 20)) (isolation-required bool))
  (let
    ((new-bed-id (+ (var-get bed-counter) u1)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set beds
      { bed-id: new-bed-id }
      {
        bed-number: bed-number,
        department: department,
        bed-type: bed-type,
        status: BED-STATUS-AVAILABLE,
        current-patient-id: none,
        last-occupied: none,
        cleaning-required: false,
        isolation-required: isolation-required,
        equipment-attached: (list)
      }
    )
    
    (var-set bed-counter new-bed-id)
    (ok new-bed-id)
  )
)

;; Optimize capacity
(define-public (optimize-capacity (department-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (ok true)
  )
)

;; read only functions

;; Get patient information
(define-read-only (get-patient-info (patient-id uint))
  (map-get? patients { patient-id: patient-id })
)

;; Get bed information
(define-read-only (get-bed-info (bed-id uint))
  (map-get? beds { bed-id: bed-id })
)

;; Get department information
(define-read-only (get-department-info (department-id uint))
  (map-get? departments { department-id: department-id })
)

;; Get transfer information
(define-read-only (get-transfer-info (transfer-id uint))
  (map-get? patient-transfers { transfer-id: transfer-id })
)

;; Get admission information
(define-read-only (get-admission-info (admission-id uint))
  (map-get? admission-records { admission-id: admission-id })
)

;; Get discharge planning
(define-read-only (get-discharge-plan (patient-id uint))
  (map-get? discharge-planning { patient-id: patient-id })
)

;; Get capacity metrics
(define-read-only (get-capacity-metrics (department-id uint) (date uint))
  (map-get? capacity-metrics { department-id: department-id, date: date })
)

;; Check bed availability
(define-read-only (check-bed-availability (department uint))
  (ok department)
)

;; Get patient census
(define-read-only (get-patient-census (department uint))
  (ok department)
)

;; Calculate occupancy rate
(define-read-only (calculate-occupancy-rate (department-id uint))
  (match (map-get? departments { department-id: department-id })
    dept-data
    (let
      (
        (total-beds (get total-beds dept-data))
        (occupied-beds (get occupied-beds dept-data))
      )
      (if (> total-beds u0)
        (ok (/ (* occupied-beds u100) total-beds))
        (ok u0)
      )
    )
    ERR-DEPARTMENT-NOT-FOUND
  )
)

;; private functions

;; Find available bed in department
(define-private (find-available-bed (department uint) (acuity uint))
  (ok (some u1)) ;; Simplified - would need iteration in full implementation
)

;; Occupy a bed
(define-private (occupy-bed (bed-id uint) (patient-id uint))
  (let
    ((bed-data (unwrap! (map-get? beds { bed-id: bed-id }) ERR-BED-NOT-FOUND)))
    (map-set beds
      { bed-id: bed-id }
      (merge bed-data {
        status: BED-STATUS-OCCUPIED,
        current-patient-id: (some patient-id),
        last-occupied: (some block-height)
      })
    )
    (ok true)
  )
)

;; Free a bed
(define-private (free-bed (bed-id uint))
  (let
    ((bed-data (unwrap! (map-get? beds { bed-id: bed-id }) ERR-BED-NOT-FOUND)))
    (map-set beds
      { bed-id: bed-id }
      (merge bed-data {
        status: BED-STATUS-CLEANING,
        current-patient-id: none,
        cleaning-required: true
      })
    )
    (ok true)
  )
)

;; Update department capacity
(define-private (update-department-capacity (department-id uint))
  (ok true)
)

;; Calculate patient flow metrics
(define-private (calculate-flow-metrics (department-id uint))
  (ok true)
)
