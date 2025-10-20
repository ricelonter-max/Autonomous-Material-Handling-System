;; Path Planning Optimizer Contract
;; Dynamic routing algorithms for autonomous vehicles and robotic systems

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-COORDINATES (err u101))
(define-constant ERR-VEHICLE-NOT-FOUND (err u102))
(define-constant ERR-PATH-ALREADY-ACTIVE (err u103))
(define-constant ERR-OBSTACLE-DETECTED (err u104))
(define-constant ERR-INVALID-PRIORITY (err u105))
(define-constant ERR-CAPACITY-EXCEEDED (err u106))

(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-VEHICLES u100)
(define-constant MAX-COORDINATES u10000)
(define-constant HIGH-PRIORITY u3)
(define-constant MEDIUM-PRIORITY u2)
(define-constant LOW-PRIORITY u1)

;; Data Variables
(define-data-var next-vehicle-id uint u1)
(define-data-var next-path-id uint u1)
(define-data-var total-active-vehicles uint u0)
(define-data-var system-efficiency uint u100)
(define-data-var total-distance-traveled uint u0)

;; Data Maps
(define-map vehicles
  { vehicle-id: uint }
  {
    owner: principal,
    position-x: uint,
    position-y: uint,
    destination-x: uint,
    destination-y: uint,
    status: (string-ascii 20),
    priority: uint,
    battery-level: uint,
    max-speed: uint,
    current-path-id: (optional uint),
    last-updated: uint
  })

(define-map paths
  { path-id: uint }
  {
    vehicle-id: uint,
    start-x: uint,
    start-y: uint,
    end-x: uint,
    end-y: uint,
    waypoints: (list 20 { x: uint, y: uint }),
    estimated-time: uint,
    actual-time: (optional uint),
    distance: uint,
    status: (string-ascii 20),
    priority: uint,
    created-at: uint,
    completed-at: (optional uint)
  })

(define-map vehicle-performance
  { vehicle-id: uint }
  {
    total-distance: uint,
    total-trips: uint,
    average-efficiency: uint,
    collision-count: uint,
    maintenance-score: uint,
    energy-consumption: uint
  })

(define-map obstacles
  { obstacle-id: uint }
  {
    position-x: uint,
    position-y: uint,
    radius: uint,
    obstacle-type: (string-ascii 30),
    is-temporary: bool,
    created-at: uint,
    expires-at: (optional uint)
  })

(define-map authorized-operators
  { operator: principal }
  { authorized: bool })

;; Authorization Functions
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller CONTRACT-OWNER)
    (default-to false (get authorized (map-get? authorized-operators { operator: caller })))))

;; Public Functions

;; Register a new vehicle in the system
(define-public (register-vehicle (position-x uint) (position-y uint) (max-speed uint) (priority uint))
  (let ((vehicle-id (var-get next-vehicle-id)))
    (asserts! (<= priority HIGH-PRIORITY) ERR-INVALID-PRIORITY)
    (asserts! (< position-x MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (< position-y MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (< (var-get total-active-vehicles) MAX-VEHICLES) ERR-CAPACITY-EXCEEDED)
    
    (map-set vehicles
      { vehicle-id: vehicle-id }
      {
        owner: tx-sender,
        position-x: position-x,
        position-y: position-y,
        destination-x: u0,
        destination-y: u0,
        status: "idle",
        priority: priority,
        battery-level: u100,
        max-speed: max-speed,
        current-path-id: none,
        last-updated: stacks-block-height
      })
    
    (map-set vehicle-performance
      { vehicle-id: vehicle-id }
      {
        total-distance: u0,
        total-trips: u0,
        average-efficiency: u100,
        collision-count: u0,
        maintenance-score: u100,
        energy-consumption: u0
      })
    
    (var-set next-vehicle-id (+ vehicle-id u1))
    (var-set total-active-vehicles (+ (var-get total-active-vehicles) u1))
    (ok vehicle-id)))

;; Create an optimized path for a vehicle
(define-public (create-path (vehicle-id uint) (destination-x uint) (destination-y uint))
  (let 
    (
      (vehicle-data (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) ERR-VEHICLE-NOT-FOUND))
      (path-id (var-get next-path-id))
      (start-x (get position-x vehicle-data))
      (start-y (get position-y vehicle-data))
      (distance (calculate-distance start-x start-y destination-x destination-y))
      (estimated-time (/ distance (get max-speed vehicle-data)))
    )
    
    (asserts! (is-eq (get owner vehicle-data) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (< destination-x MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (< destination-y MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (is-none (get current-path-id vehicle-data)) ERR-PATH-ALREADY-ACTIVE)
    
    ;; Create the path record
    (map-set paths
      { path-id: path-id }
      {
        vehicle-id: vehicle-id,
        start-x: start-x,
        start-y: start-y,
        end-x: destination-x,
        end-y: destination-y,
        waypoints: (generate-waypoints start-x start-y destination-x destination-y),
        estimated-time: estimated-time,
        actual-time: none,
        distance: distance,
        status: "active",
        priority: (get priority vehicle-data),
        created-at: stacks-block-height,
        completed-at: none
      })
    
    ;; Update vehicle with destination and path
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle-data {
        destination-x: destination-x,
        destination-y: destination-y,
        status: "moving",
        current-path-id: (some path-id),
        last-updated: stacks-block-height
      }))
    
    (var-set next-path-id (+ path-id u1))
    (ok path-id)))

;; Update vehicle position
(define-public (update-vehicle-position (vehicle-id uint) (new-x uint) (new-y uint))
  (let 
    (
      (vehicle-data (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) ERR-VEHICLE-NOT-FOUND))
      (old-x (get position-x vehicle-data))
      (old-y (get position-y vehicle-data))
      (distance-moved (calculate-distance old-x old-y new-x new-y))
    )
    
    (asserts! (is-eq (get owner vehicle-data) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (< new-x MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (< new-y MAX-COORDINATES) ERR-INVALID-COORDINATES)
    
    ;; Update vehicle position
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle-data {
        position-x: new-x,
        position-y: new-y,
        last-updated: stacks-block-height
      }))
    
    ;; Update performance metrics
    (let ((perf-data (default-to 
                       { total-distance: u0, total-trips: u0, average-efficiency: u100, 
                         collision-count: u0, maintenance-score: u100, energy-consumption: u0 }
                       (map-get? vehicle-performance { vehicle-id: vehicle-id }))))
      (map-set vehicle-performance
        { vehicle-id: vehicle-id }
        (merge perf-data {
          total-distance: (+ (get total-distance perf-data) distance-moved)
        })))
    
    (var-set total-distance-traveled (+ (var-get total-distance-traveled) distance-moved))
    (ok true)))

;; Add obstacle to the system
(define-public (add-obstacle (x uint) (y uint) (radius uint) (obstacle-type (string-ascii 30)) (is-temporary bool))
  (let ((obstacle-id (+ (var-get next-path-id) u1000)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (< x MAX-COORDINATES) ERR-INVALID-COORDINATES)
    (asserts! (< y MAX-COORDINATES) ERR-INVALID-COORDINATES)
    
    (map-set obstacles
      { obstacle-id: obstacle-id }
      {
        position-x: x,
        position-y: y,
        radius: radius,
        obstacle-type: obstacle-type,
        is-temporary: is-temporary,
        created-at: stacks-block-height,
        expires-at: (if is-temporary (some (+ stacks-block-height u1000)) none)
      })
    
    (ok obstacle-id)))

;; Authorize operator to manage system
(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-operators { operator: operator } { authorized: true })
    (ok true)))

;; Complete a path when vehicle reaches destination
(define-public (complete-path (vehicle-id uint))
  (let 
    (
      (vehicle-data (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) ERR-VEHICLE-NOT-FOUND))
      (path-id-opt (get current-path-id vehicle-data))
    )
    
    (asserts! (is-eq (get owner vehicle-data) tx-sender) ERR-NOT-AUTHORIZED)
    
    (match path-id-opt
      path-id
      (let ((path-data (unwrap! (map-get? paths { path-id: path-id }) ERR-VEHICLE-NOT-FOUND)))
        ;; Update path status
        (map-set paths
          { path-id: path-id }
          (merge path-data {
            status: "completed",
            actual-time: (some (- stacks-block-height (get created-at path-data))),
            completed-at: (some stacks-block-height)
          }))
        
        ;; Update vehicle status
        (map-set vehicles
          { vehicle-id: vehicle-id }
          (merge vehicle-data {
            status: "idle",
            current-path-id: none
          }))
        
        ;; Update performance metrics
        (let ((perf-data (default-to 
                           { total-distance: u0, total-trips: u0, average-efficiency: u100, 
                             collision-count: u0, maintenance-score: u100, energy-consumption: u0 }
                           (map-get? vehicle-performance { vehicle-id: vehicle-id }))))
          (map-set vehicle-performance
            { vehicle-id: vehicle-id }
            (merge perf-data {
              total-trips: (+ (get total-trips perf-data) u1)
            })))
        
        (var-set total-distance-traveled (+ (var-get total-distance-traveled) (get distance path-data)))
        (ok true))
      (ok false))))

;; Read-only Functions

(define-read-only (get-vehicle-info (vehicle-id uint))
  (map-get? vehicles { vehicle-id: vehicle-id }))

(define-read-only (get-path-info (path-id uint))
  (map-get? paths { path-id: path-id }))

(define-read-only (get-vehicle-performance (vehicle-id uint))
  (map-get? vehicle-performance { vehicle-id: vehicle-id }))

(define-read-only (get-system-stats)
  {
    total-vehicles: (var-get total-active-vehicles),
    system-efficiency: (var-get system-efficiency),
    total-distance: (var-get total-distance-traveled)
  })

(define-read-only (calculate-optimal-route (start-x uint) (start-y uint) (end-x uint) (end-y uint))
  (let 
    (
      (distance (calculate-distance start-x start-y end-x end-y))
      (has-obstacles false)
    )
    {
      distance: distance,
      has-obstacles: has-obstacles,
      waypoints: (generate-waypoints start-x start-y end-x end-y)
    }))

;; Private Helper Functions

(define-private (calculate-distance (x1 uint) (y1 uint) (x2 uint) (y2 uint))
  (let 
    (
      (dx (if (>= x2 x1) (- x2 x1) (- x1 x2)))
      (dy (if (>= y2 y1) (- y2 y1) (- y1 y2)))
    )
    (+ dx dy))) ;; Manhattan distance for simplicity

(define-private (generate-waypoints (start-x uint) (start-y uint) (end-x uint) (end-y uint))
  ;; Simplified waypoint generation
  (list 
    { x: start-x, y: start-y }
    { x: (/ (+ start-x end-x) u2), y: (/ (+ start-y end-y) u2) }
    { x: end-x, y: end-y }
  ))

