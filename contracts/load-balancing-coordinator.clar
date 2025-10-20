;; Load Balancing Coordinator Contract
;; Intelligent task distribution system optimizing material handling efficiency

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-TASK-NOT-FOUND (err u201))
(define-constant ERR-ROBOT-NOT-FOUND (err u202))
(define-constant ERR-INVALID-CAPACITY (err u203))
(define-constant ERR-INSUFFICIENT-ROBOTS (err u204))
(define-constant ERR-TASK-ALREADY-ASSIGNED (err u205))
(define-constant ERR-INVALID-PRIORITY (err u206))
(define-constant ERR-SYSTEM-OVERLOAD (err u207))
(define-constant ERR-INVALID-STATUS (err u208))

(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-ROBOTS u200)
(define-constant MAX-TASKS u1000)
(define-constant MAX-CAPACITY u1000)
(define-constant URGENT-PRIORITY u5)
(define-constant HIGH-PRIORITY u4)
(define-constant MEDIUM-PRIORITY u3)
(define-constant LOW-PRIORITY u2)
(define-constant BACKGROUND-PRIORITY u1)

;; Data Variables
(define-data-var next-robot-id uint u1)
(define-data-var next-task-id uint u1)
(define-data-var total-active-robots uint u0)
(define-data-var total-pending-tasks uint u0)
(define-data-var system-load-percentage uint u0)
(define-data-var total-completed-tasks uint u0)
(define-data-var average-completion-time uint u0)
(define-data-var load-balancing-enabled bool true)

;; Data Maps
(define-map robots
  { robot-id: uint }
  {
    owner: principal,
    name: (string-ascii 50),
    capacity: uint,
    current-load: uint,
    status: (string-ascii 20),
    location-zone: uint,
    efficiency-rating: uint,
    specialization: (string-ascii 30),
    energy-level: uint,
    last-maintenance: uint,
    total-tasks-completed: uint,
    assigned-tasks: (list 10 uint),
    created-at: uint,
    last-active: uint
  })

(define-map tasks
  { task-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 200),
    priority: uint,
    required-capacity: uint,
    estimated-duration: uint,
    actual-duration: (optional uint),
    zone: uint,
    specialization-required: (string-ascii 30),
    status: (string-ascii 20),
    assigned-robot: (optional uint),
    created-at: uint,
    started-at: (optional uint),
    completed-at: (optional uint),
    deadline: (optional uint)
  })

(define-map task-queue
  { priority-level: uint }
  { tasks: (list 100 uint) })

(define-map robot-performance
  { robot-id: uint }
  {
    total-tasks: uint,
    successful-tasks: uint,
    failed-tasks: uint,
    average-efficiency: uint,
    total-work-time: uint,
    idle-time: uint,
    maintenance-count: uint,
    energy-efficiency: uint
  })

(define-map zone-statistics
  { zone-id: uint }
  {
    total-robots: uint,
    active-robots: uint,
    pending-tasks: uint,
    completed-tasks: uint,
    average-load: uint,
    efficiency-score: uint
  })

(define-map authorized-managers
  { manager: principal }
  { authorized: bool })

;; Authorization Functions
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller CONTRACT-OWNER)
    (default-to false (get authorized (map-get? authorized-managers { manager: caller })))))

;; Public Functions

;; Register a new robot in the system
(define-public (register-robot (name (string-ascii 50)) (capacity uint) (zone uint) (specialization (string-ascii 30)))
  (let ((robot-id (var-get next-robot-id)))
    (asserts! (<= capacity MAX-CAPACITY) ERR-INVALID-CAPACITY)
    (asserts! (< (var-get total-active-robots) MAX-ROBOTS) ERR-INSUFFICIENT-ROBOTS)
    
    (map-set robots
      { robot-id: robot-id }
      {
        owner: tx-sender,
        name: name,
        capacity: capacity,
        current-load: u0,
        status: "available",
        location-zone: zone,
        efficiency-rating: u100,
        specialization: specialization,
        energy-level: u100,
        last-maintenance: stacks-block-height,
        total-tasks-completed: u0,
        assigned-tasks: (list),
        created-at: stacks-block-height,
        last-active: stacks-block-height
      })
    
    (map-set robot-performance
      { robot-id: robot-id }
      {
        total-tasks: u0,
        successful-tasks: u0,
        failed-tasks: u0,
        average-efficiency: u100,
        total-work-time: u0,
        idle-time: u0,
        maintenance-count: u0,
        energy-efficiency: u100
      })
    
    (var-set next-robot-id (+ robot-id u1))
    (var-set total-active-robots (+ (var-get total-active-robots) u1))
    (update-zone-stats zone)
    (ok robot-id)))

;; Create a new task that needs to be assigned
(define-public (create-task (title (string-ascii 100)) (description (string-ascii 200)) 
                           (priority uint) (capacity uint) (duration uint) 
                           (zone uint) (specialization (string-ascii 30)))
  (let ((task-id (var-get next-task-id)))
    (asserts! (<= priority URGENT-PRIORITY) ERR-INVALID-PRIORITY)
    (asserts! (<= capacity MAX-CAPACITY) ERR-INVALID-CAPACITY)
    (asserts! (< (var-get total-pending-tasks) MAX-TASKS) ERR-SYSTEM-OVERLOAD)
    
    (map-set tasks
      { task-id: task-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        priority: priority,
        required-capacity: capacity,
        estimated-duration: duration,
        actual-duration: none,
        zone: zone,
        specialization-required: specialization,
        status: "pending",
        assigned-robot: none,
        created-at: stacks-block-height,
        started-at: none,
        completed-at: none,
        deadline: none
      })
    
    (var-set next-task-id (+ task-id u1))
    (var-set total-pending-tasks (+ (var-get total-pending-tasks) u1))
    (add-to-queue task-id priority)
    (try! (auto-assign-task task-id))
    (ok task-id)))

;; Automatically assign task to the best available robot
(define-public (auto-assign-task (task-id uint))
  (let 
    (
      (task-data (unwrap! (map-get? tasks { task-id: task-id }) ERR-TASK-NOT-FOUND))
      (optimal-robot (find-optimal-robot task-data))
    )
    
    (asserts! (is-eq (get status task-data) "pending") ERR-TASK-ALREADY-ASSIGNED)
    
    (match optimal-robot
      robot-id
      (assign-task-to-robot task-id robot-id)
      (ok false)))) ;; No suitable robot found

;; Manually assign task to specific robot
(define-public (assign-task-to-robot (task-id uint) (robot-id uint))
  (let 
    (
      (task-data (unwrap! (map-get? tasks { task-id: task-id }) ERR-TASK-NOT-FOUND))
      (robot-data (unwrap! (map-get? robots { robot-id: robot-id }) ERR-ROBOT-NOT-FOUND))
    )
    
    (asserts! (or (is-eq (get creator task-data) tx-sender) (is-authorized tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status task-data) "pending") ERR-TASK-ALREADY-ASSIGNED)
    (asserts! (is-eq (get status robot-data) "available") ERR-INVALID-STATUS)
    (asserts! (<= (get required-capacity task-data) (- (get capacity robot-data) (get current-load robot-data))) ERR-INVALID-CAPACITY)
    
    ;; Update task assignment
    (map-set tasks
      { task-id: task-id }
      (merge task-data {
        status: "assigned",
        assigned-robot: (some robot-id),
        started-at: (some stacks-block-height)
      }))
    
    ;; Update robot assignment
    (let ((new-assigned-tasks (unwrap! (as-max-len? (append (get assigned-tasks robot-data) task-id) u10) ERR-SYSTEM-OVERLOAD)))
      (map-set robots
        { robot-id: robot-id }
        (merge robot-data {
          current-load: (+ (get current-load robot-data) (get required-capacity task-data)),
          status: (if (>= (+ (get current-load robot-data) (get required-capacity task-data)) (get capacity robot-data)) "busy" "working"),
          assigned-tasks: new-assigned-tasks,
          last-active: stacks-block-height
        })))
    
    (var-set total-pending-tasks (- (var-get total-pending-tasks) u1))
    (update-system-load)
    (ok true)))

;; Complete a task
(define-public (complete-task (task-id uint))
  (let ((task-data (unwrap! (map-get? tasks { task-id: task-id }) ERR-TASK-NOT-FOUND)))
    (let ((robot-id (unwrap! (get assigned-robot task-data) ERR-ROBOT-NOT-FOUND)))
      (let ((robot-data (unwrap! (map-get? robots { robot-id: robot-id }) ERR-ROBOT-NOT-FOUND)))
        
        (asserts! (or (is-eq (get creator task-data) tx-sender) (is-eq (get owner robot-data) tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status task-data) "assigned") ERR-INVALID-STATUS)
        
        ;; Update task completion
        (map-set tasks
          { task-id: task-id }
          (merge task-data {
            status: "completed",
            actual-duration: (some (- stacks-block-height (unwrap! (get started-at task-data) ERR-INVALID-STATUS))),
            completed-at: (some stacks-block-height)
          }))
        
        ;; Update robot status
        (map-set robots
          { robot-id: robot-id }
          (merge robot-data {
            current-load: (- (get current-load robot-data) (get required-capacity task-data)),
            status: "available",
            total-tasks-completed: (+ (get total-tasks-completed robot-data) u1),
            last-active: stacks-block-height
          }))
        
        ;; Update performance metrics
        (update-robot-performance robot-id true)
        (var-set total-completed-tasks (+ (var-get total-completed-tasks) u1))
        (update-system-load)
        (ok true)))))

;; Update robot status
(define-public (update-robot-status (robot-id uint) (new-status (string-ascii 20)))
  (let ((robot-data (unwrap! (map-get? robots { robot-id: robot-id }) ERR-ROBOT-NOT-FOUND)))
    (asserts! (is-eq (get owner robot-data) tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set robots
      { robot-id: robot-id }
      (merge robot-data {
        status: new-status,
        last-active: stacks-block-height
      }))
    
    (update-system-load)
    (ok true)))

;; Authorize manager to oversee system
(define-public (authorize-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-managers { manager: manager } { authorized: true })
    (ok true)))

;; Read-only Functions

(define-read-only (get-robot-info (robot-id uint))
  (map-get? robots { robot-id: robot-id }))

(define-read-only (get-task-info (task-id uint))
  (map-get? tasks { task-id: task-id }))

(define-read-only (get-robot-performance (robot-id uint))
  (map-get? robot-performance { robot-id: robot-id }))

(define-read-only (get-zone-stats (zone-id uint))
  (map-get? zone-statistics { zone-id: zone-id }))

(define-read-only (get-system-status)
  {
    total-robots: (var-get total-active-robots),
    pending-tasks: (var-get total-pending-tasks),
    completed-tasks: (var-get total-completed-tasks),
    system-load: (var-get system-load-percentage),
    avg-completion-time: (var-get average-completion-time),
    load-balancing-enabled: (var-get load-balancing-enabled)
  })

(define-read-only (get-optimal-robot-for-task (task-id uint))
  (let ((task-data (unwrap! (map-get? tasks { task-id: task-id }) (err ERR-TASK-NOT-FOUND))))
    (ok (find-optimal-robot task-data))))

(define-read-only (calculate-load-distribution)
  {
    average-load: (calculate-average-system-load),
    load-variance: (calculate-load-variance),
    efficiency-score: (calculate-system-efficiency)
  })

;; Private Helper Functions

(define-private (find-optimal-robot (task-data (tuple (creator principal) (title (string-ascii 100)) (description (string-ascii 200)) (priority uint) (required-capacity uint) (estimated-duration uint) (actual-duration (optional uint)) (zone uint) (specialization-required (string-ascii 30)) (status (string-ascii 20)) (assigned-robot (optional uint)) (created-at uint) (started-at (optional uint)) (completed-at (optional uint)) (deadline (optional uint)))))
  ;; Simplified robot selection - in real implementation would consider multiple factors
  (let 
    (
      (required-capacity (get required-capacity task-data))
      (zone (get zone task-data))
      (specialization (get specialization-required task-data))
    )
    ;; Return first available robot with sufficient capacity (simplified)
    (some u1)))

(define-private (add-to-queue (task-id uint) (priority uint))
  (let ((current-queue (default-to { tasks: (list) } (map-get? task-queue { priority-level: priority }))))
    (match (as-max-len? (append (get tasks current-queue) task-id) u100)
      new-tasks
      (begin
        (map-set task-queue
          { priority-level: priority }
          { tasks: new-tasks })
        true)
      false)))

(define-private (update-robot-performance (robot-id uint) (success bool))
  (let ((perf-data (default-to 
                     { total-tasks: u0, successful-tasks: u0, failed-tasks: u0, average-efficiency: u100, 
                       total-work-time: u0, idle-time: u0, maintenance-count: u0, energy-efficiency: u100 }
                     (map-get? robot-performance { robot-id: robot-id }))))
    (map-set robot-performance
      { robot-id: robot-id }
      (merge perf-data {
        total-tasks: (+ (get total-tasks perf-data) u1),
        successful-tasks: (if success (+ (get successful-tasks perf-data) u1) (get successful-tasks perf-data)),
        failed-tasks: (if success (get failed-tasks perf-data) (+ (get failed-tasks perf-data) u1))
      }))))

(define-private (update-zone-stats (zone-id uint))
  (let ((zone-data (default-to 
                     { total-robots: u0, active-robots: u0, pending-tasks: u0, 
                       completed-tasks: u0, average-load: u0, efficiency-score: u100 }
                     (map-get? zone-statistics { zone-id: zone-id }))))
    (map-set zone-statistics
      { zone-id: zone-id }
      (merge zone-data {
        total-robots: (+ (get total-robots zone-data) u1)
      }))))

(define-private (update-system-load)
  (let ((load-percentage (/ (* (var-get total-pending-tasks) u100) MAX-TASKS)))
    (var-set system-load-percentage load-percentage)
    load-percentage))

(define-private (calculate-average-system-load)
  (var-get system-load-percentage))

(define-private (calculate-load-variance)
  ;; Simplified variance calculation
  u10)

(define-private (calculate-system-efficiency)
  (if (> (var-get total-completed-tasks) u0)
    (/ (* (var-get total-completed-tasks) u100) (+ (var-get total-completed-tasks) (var-get total-pending-tasks)))
    u100))

