;; Flow State Priming Engine Contract
;; Calibrates light, sound, and task selection for rapid immersion

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-params (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-session-not-found (err u205))
(define-constant err-profile-exists (err u206))
(define-constant err-invalid-rating (err u207))
(define-constant err-template-limit (err u208))

;; Configuration constants
(define-constant max-templates-per-user u50)
(define-constant max-light-intensity u100)
(define-constant max-sound-level u100)
(define-constant max-task-complexity u10)

;; Data Variables
(define-data-var profile-counter uint u0)
(define-data-var session-counter uint u0)
(define-data-var template-counter uint u0)
(define-data-var total-flow-sessions uint u0)
(define-data-var total-flow-time-blocks uint u0)

;; Data Maps

;; Environmental Profiles - optimal conditions for different work types
(define-map environmental-profiles
  { profile-id: uint }
  {
    creator: principal,
    name: (string-ascii 64),
    work-type: (string-ascii 32),
    light-intensity: uint,
    light-temperature: uint,
    sound-level: uint,
    sound-type: (string-ascii 32),
    preferred-duration: uint,
    task-complexity: uint,
    active: bool,
    usage-count: uint
  }
)

;; Flow Sessions - tracked immersion periods
(define-map flow-sessions
  { session-id: uint }
  {
    user: principal,
    profile-id: uint,
    start-block: uint,
    end-block: (optional uint),
    planned-duration: uint,
    actual-duration: (optional uint),
    flow-achieved: bool,
    productivity-rating: (optional uint),
    interruptions: uint,
    notes: (optional (string-ascii 256))
  }
)

;; Session Templates - pre-configured parameters
(define-map session-templates
  { template-id: uint }
  {
    creator: principal,
    name: (string-ascii 64),
    description: (string-ascii 256),
    profile-id: uint,
    duration-blocks: uint,
    warm-up-blocks: uint,
    cool-down-blocks: uint,
    public: bool,
    times-used: uint
  }
)

;; User Analytics - performance tracking
(define-map user-analytics
  { user: principal }
  {
    total-sessions: uint,
    successful-flows: uint,
    total-flow-blocks: uint,
    avg-productivity-rating: uint,
    favorite-profile-id: (optional uint),
    best-time-of-day: (optional uint),
    total-interruptions: uint,
    templates-created: uint,
    last-session-block: uint
  }
)

;; User Profile Preferences
(define-map user-profile-ratings
  { user: principal, profile-id: uint }
  {
    times-used: uint,
    success-rate: uint,
    avg-rating: uint,
    last-used: uint
  }
)

;; Template Ownership
(define-map user-templates
  { user: principal, template-id: uint }
  { active: bool }
)

;; Adaptive Learning Data
(define-map flow-state-insights
  { user: principal, profile-id: uint }
  {
    optimal-duration: uint,
    best-light-intensity: uint,
    best-sound-level: uint,
    peak-performance-time: uint,
    recommended-complexity: uint,
    confidence-score: uint
  }
)

;; Read-only functions

(define-read-only (get-environmental-profile (profile-id uint))
  (map-get? environmental-profiles { profile-id: profile-id })
)

(define-read-only (get-flow-session (session-id uint))
  (map-get? flow-sessions { session-id: session-id })
)

(define-read-only (get-session-template (template-id uint))
  (map-get? session-templates { template-id: template-id })
)

(define-read-only (get-user-analytics (user principal))
  (map-get? user-analytics { user: user })
)

(define-read-only (get-user-profile-rating (user principal) (profile-id uint))
  (map-get? user-profile-ratings { user: user, profile-id: profile-id })
)

(define-read-only (get-flow-insights (user principal) (profile-id uint))
  (map-get? flow-state-insights { user: user, profile-id: profile-id })
)

(define-read-only (get-global-stats)
  (ok {
    total-profiles: (var-get profile-counter),
    total-sessions: (var-get session-counter),
    total-templates: (var-get template-counter),
    total-flow-sessions: (var-get total-flow-sessions),
    total-flow-time-blocks: (var-get total-flow-time-blocks)
  })
)

(define-read-only (calculate-success-rate (user principal))
  (match (map-get? user-analytics { user: user })
    analytics
      (if (> (get total-sessions analytics) u0)
        (ok (/ (* (get successful-flows analytics) u100) (get total-sessions analytics)))
        (ok u0)
      )
    (ok u0)
  )
)

;; Public functions

;; Create environmental profile
(define-public (create-environmental-profile
  (name (string-ascii 64))
  (work-type (string-ascii 32))
  (light-intensity uint)
  (light-temperature uint)
  (sound-level uint)
  (sound-type (string-ascii 32))
  (preferred-duration uint)
  (task-complexity uint)
)
  (let
    (
      (new-id (+ (var-get profile-counter) u1))
    )
    ;; Validations
    (asserts! (<= light-intensity max-light-intensity) err-invalid-params)
    (asserts! (<= sound-level max-sound-level) err-invalid-params)
    (asserts! (<= task-complexity max-task-complexity) err-invalid-params)
    (asserts! (> preferred-duration u0) err-invalid-params)
    
    (map-set environmental-profiles
      { profile-id: new-id }
      {
        creator: tx-sender,
        name: name,
        work-type: work-type,
        light-intensity: light-intensity,
        light-temperature: light-temperature,
        sound-level: sound-level,
        sound-type: sound-type,
        preferred-duration: preferred-duration,
        task-complexity: task-complexity,
        active: true,
        usage-count: u0
      }
    )
    
    (var-set profile-counter new-id)
    (ok new-id)
  )
)

;; Start a flow session
(define-public (start-flow-session (profile-id uint) (planned-duration uint))
  (let
    (
      (new-session-id (+ (var-get session-counter) u1))
      (profile (unwrap! (map-get? environmental-profiles { profile-id: profile-id }) err-not-found))
      (user-stats (default-to
        {
          total-sessions: u0,
          successful-flows: u0,
          total-flow-blocks: u0,
          avg-productivity-rating: u0,
          favorite-profile-id: none,
          best-time-of-day: none,
          total-interruptions: u0,
          templates-created: u0,
          last-session-block: u0
        }
        (map-get? user-analytics { user: tx-sender })
      ))
    )
    (asserts! (get active profile) err-not-found)
    (asserts! (> planned-duration u0) err-invalid-params)
    
    ;; Create session
    (map-set flow-sessions
      { session-id: new-session-id }
      {
        user: tx-sender,
        profile-id: profile-id,
        start-block: stacks-block-height,
        end-block: none,
        planned-duration: planned-duration,
        actual-duration: none,
        flow-achieved: false,
        productivity-rating: none,
        interruptions: u0,
        notes: none
      }
    )
    
    ;; Update profile usage
    (map-set environmental-profiles
      { profile-id: profile-id }
      (merge profile {
        usage-count: (+ (get usage-count profile) u1)
      })
    )
    
    ;; Update user stats
    (map-set user-analytics
      { user: tx-sender }
      (merge user-stats {
        total-sessions: (+ (get total-sessions user-stats) u1),
        last-session-block: stacks-block-height
      })
    )
    
    (var-set session-counter new-session-id)
    (ok new-session-id)
  )
)

;; End flow session with results
(define-public (end-flow-session
  (session-id uint)
  (flow-achieved bool)
  (productivity-rating uint)
  (interruptions uint)
  (notes (optional (string-ascii 256)))
)
  (let
    (
      (session (unwrap! (map-get? flow-sessions { session-id: session-id }) err-session-not-found))
      (actual-duration (- stacks-block-height (get start-block session)))
      (user-stats (unwrap! (map-get? user-analytics { user: tx-sender }) err-not-found))
      (profile-rating (default-to
        { times-used: u0, success-rate: u0, avg-rating: u0, last-used: u0 }
        (map-get? user-profile-ratings { user: tx-sender, profile-id: (get profile-id session) })
      ))
    )
    ;; Validations
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-none (get end-block session)) err-invalid-params)
    (asserts! (<= productivity-rating u10) err-invalid-rating)
    
    ;; Update session
    (map-set flow-sessions
      { session-id: session-id }
      (merge session {
        end-block: (some stacks-block-height),
        actual-duration: (some actual-duration),
        flow-achieved: flow-achieved,
        productivity-rating: (some productivity-rating),
        interruptions: interruptions,
        notes: notes
      })
    )
    
    ;; Update user analytics
    (let
      (
        (new-successful-flows (if flow-achieved
          (+ (get successful-flows user-stats) u1)
          (get successful-flows user-stats)
        ))
        (new-total-flow-blocks (+ (get total-flow-blocks user-stats) actual-duration))
        (total-sessions (get total-sessions user-stats))
        (current-avg-rating (get avg-productivity-rating user-stats))
        (new-avg-rating (/ (+ (* current-avg-rating (- total-sessions u1)) productivity-rating) total-sessions))
      )
      (map-set user-analytics
        { user: tx-sender }
        (merge user-stats {
          successful-flows: new-successful-flows,
          total-flow-blocks: new-total-flow-blocks,
          avg-productivity-rating: new-avg-rating,
          total-interruptions: (+ (get total-interruptions user-stats) interruptions)
        })
      )
    )
    
    ;; Update profile rating
    (let
      (
        (new-times-used (+ (get times-used profile-rating) u1))
        (new-success-rate (if flow-achieved
          (/ (* (+ (* (get success-rate profile-rating) (get times-used profile-rating)) u100) u1) new-times-used)
          (/ (* (get success-rate profile-rating) (get times-used profile-rating)) new-times-used)
        ))
        (new-avg-rating (/ (+ (* (get avg-rating profile-rating) (get times-used profile-rating)) productivity-rating) new-times-used))
      )
      (map-set user-profile-ratings
        { user: tx-sender, profile-id: (get profile-id session) }
        {
          times-used: new-times-used,
          success-rate: new-success-rate,
          avg-rating: new-avg-rating,
          last-used: stacks-block-height
        }
      )
    )
    
    ;; Update global stats
    (if flow-achieved
      (begin
        (var-set total-flow-sessions (+ (var-get total-flow-sessions) u1))
        (var-set total-flow-time-blocks (+ (var-get total-flow-time-blocks) actual-duration))
      )
      true
    )
    
    (ok true)
  )
)

;; Record interruption during session
(define-public (record-interruption (session-id uint))
  (let
    (
      (session (unwrap! (map-get? flow-sessions { session-id: session-id }) err-session-not-found))
    )
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-none (get end-block session)) err-invalid-params)
    
    (map-set flow-sessions
      { session-id: session-id }
      (merge session {
        interruptions: (+ (get interruptions session) u1)
      })
    )
    
    (ok true)
  )
)

;; Create session template
(define-public (create-session-template
  (name (string-ascii 64))
  (description (string-ascii 256))
  (profile-id uint)
  (duration-blocks uint)
  (warm-up-blocks uint)
  (cool-down-blocks uint)
  (public bool)
)
  (let
    (
      (new-template-id (+ (var-get template-counter) u1))
      (user-stats (unwrap! (map-get? user-analytics { user: tx-sender }) err-not-found))
    )
    ;; Validations
    (asserts! (is-some (map-get? environmental-profiles { profile-id: profile-id })) err-not-found)
    (asserts! (< (get templates-created user-stats) max-templates-per-user) err-template-limit)
    (asserts! (> duration-blocks u0) err-invalid-params)
    
    (map-set session-templates
      { template-id: new-template-id }
      {
        creator: tx-sender,
        name: name,
        description: description,
        profile-id: profile-id,
        duration-blocks: duration-blocks,
        warm-up-blocks: warm-up-blocks,
        cool-down-blocks: cool-down-blocks,
        public: public,
        times-used: u0
      }
    )
    
    (map-set user-templates
      { user: tx-sender, template-id: new-template-id }
      { active: true }
    )
    
    (map-set user-analytics
      { user: tx-sender }
      (merge user-stats {
        templates-created: (+ (get templates-created user-stats) u1)
      })
    )
    
    (var-set template-counter new-template-id)
    (ok new-template-id)
  )
)

;; Use a template to start session
(define-public (use-template (template-id uint))
  (let
    (
      (template (unwrap! (map-get? session-templates { template-id: template-id }) err-not-found))
    )
    ;; Update template usage
    (map-set session-templates
      { template-id: template-id }
      (merge template {
        times-used: (+ (get times-used template) u1)
      })
    )
    
    ;; Start session with template parameters
    (start-flow-session (get profile-id template) (get duration-blocks template))
  )
)

;; Update environmental profile
(define-public (update-profile-settings
  (profile-id uint)
  (light-intensity uint)
  (sound-level uint)
  (task-complexity uint)
)
  (let
    (
      (profile (unwrap! (map-get? environmental-profiles { profile-id: profile-id }) err-not-found))
    )
    (asserts! (is-eq (get creator profile) tx-sender) err-unauthorized)
    (asserts! (<= light-intensity max-light-intensity) err-invalid-params)
    (asserts! (<= sound-level max-sound-level) err-invalid-params)
    (asserts! (<= task-complexity max-task-complexity) err-invalid-params)
    
    (map-set environmental-profiles
      { profile-id: profile-id }
      (merge profile {
        light-intensity: light-intensity,
        sound-level: sound-level,
        task-complexity: task-complexity
      })
    )
    
    (ok true)
  )
)

;; Deactivate profile
(define-public (deactivate-profile (profile-id uint))
  (let
    (
      (profile (unwrap! (map-get? environmental-profiles { profile-id: profile-id }) err-not-found))
    )
    (asserts! (is-eq (get creator profile) tx-sender) err-unauthorized)
    
    (map-set environmental-profiles
      { profile-id: profile-id }
      (merge profile { active: false })
    )
    
    (ok true)
  )
)

;; Generate personalized recommendations
(define-public (generate-flow-insights (profile-id uint))
  (let
    (
      (profile-rating (unwrap! (map-get? user-profile-ratings { user: tx-sender, profile-id: profile-id }) err-not-found))
      (profile (unwrap! (map-get? environmental-profiles { profile-id: profile-id }) err-not-found))
      (confidence (if (>= (get times-used profile-rating) u10) u90 
                   (if (>= (get times-used profile-rating) u5) u70 u50)))
    )
    (map-set flow-state-insights
      { user: tx-sender, profile-id: profile-id }
      {
        optimal-duration: (get preferred-duration profile),
        best-light-intensity: (get light-intensity profile),
        best-sound-level: (get sound-level profile),
        peak-performance-time: stacks-block-height,
        recommended-complexity: (get task-complexity profile),
        confidence-score: confidence
      }
    )
    
    (ok confidence)
  )
)

;; title: flow-state-priming-engine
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

