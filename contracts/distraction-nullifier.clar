;; Distraction Nullifier Contract
;; Intercepts dopamine traps and replaces them with inert placeholders

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-session-active (err u104))
(define-constant err-session-not-active (err u105))
(define-constant err-insufficient-stake (err u106))
(define-constant err-unauthorized (err u107))
(define-constant err-session-expired (err u108))
(define-constant err-invalid-duration (err u109))

;; Minimum stake amount (in micro-STX)
(define-constant min-stake-amount u1000000)

;; Maximum session duration in blocks (approximately 24 hours)
(define-constant max-session-duration u144)

;; Data Variables
(define-data-var distraction-counter uint u0)
(define-data-var session-counter uint u0)
(define-data-var total-stakes-locked uint u0)
(define-data-var total-rewards-distributed uint u0)

;; Data Maps

;; Distraction Registry - catalog of common productivity traps
(define-map distractions
  { distraction-id: uint }
  {
    name: (string-ascii 64),
    category: (string-ascii 32),
    severity: uint,
    registered-by: principal,
    active: bool,
    nullification-count: uint
  }
)

;; Focus Sessions - time-locked commitment periods
(define-map focus-sessions
  { session-id: uint }
  {
    user: principal,
    stake-amount: uint,
    start-block: uint,
    duration-blocks: uint,
    status: (string-ascii 16),
    distractions-blocked: uint,
    completed-at: (optional uint)
  }
)

;; User Profiles - individual patterns and statistics
(define-map user-profiles
  { user: principal }
  {
    total-sessions: uint,
    completed-sessions: uint,
    failed-sessions: uint,
    current-streak: uint,
    longest-streak: uint,
    total-focus-blocks: uint,
    total-stakes-earned: uint,
    total-stakes-lost: uint,
    active-session-id: (optional uint)
  }
)

;; User distraction interactions
(define-map user-distraction-blocks
  { user: principal, distraction-id: uint }
  { blocks-count: uint, last-blocked-at: uint }
)

;; Nullification protocols
(define-map nullification-rules
  { distraction-id: uint }
  {
    auto-block: bool,
    stake-penalty-percent: uint,
    cooldown-blocks: uint
  }
)

;; Read-only functions

(define-read-only (get-distraction (distraction-id uint))
  (map-get? distractions { distraction-id: distraction-id })
)

(define-read-only (get-session (session-id uint))
  (map-get? focus-sessions { session-id: session-id })
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-total-distractions)
  (ok (var-get distraction-counter))
)

(define-read-only (get-total-sessions)
  (ok (var-get session-counter))
)

(define-read-only (get-contract-stats)
  (ok {
    total-distractions: (var-get distraction-counter),
    total-sessions: (var-get session-counter),
    total-stakes-locked: (var-get total-stakes-locked),
    total-rewards-distributed: (var-get total-rewards-distributed)
  })
)

(define-read-only (get-user-distraction-stats (user principal) (distraction-id uint))
  (map-get? user-distraction-blocks { user: user, distraction-id: distraction-id })
)

(define-read-only (get-nullification-rule (distraction-id uint))
  (map-get? nullification-rules { distraction-id: distraction-id })
)

(define-read-only (is-session-active (session-id uint))
  (match (map-get? focus-sessions { session-id: session-id })
    session (ok (is-eq (get status session) "active"))
    (err err-not-found)
  )
)

;; Public functions

;; Register a new distraction source
(define-public (register-distraction (name (string-ascii 64)) (category (string-ascii 32)) (severity uint))
  (let
    (
      (new-id (+ (var-get distraction-counter) u1))
    )
    (asserts! (<= severity u10) err-invalid-amount)
    (asserts! (is-none (map-get? distractions { distraction-id: new-id })) err-already-exists)
    
    (map-set distractions
      { distraction-id: new-id }
      {
        name: name,
        category: category,
        severity: severity,
        registered-by: tx-sender,
        active: true,
        nullification-count: u0
      }
    )
    
    (var-set distraction-counter new-id)
    (ok new-id)
  )
)

;; Create a focus session with stake commitment
(define-public (create-focus-session (duration-blocks uint) (stake-amount uint))
  (let
    (
      (new-session-id (+ (var-get session-counter) u1))
      (user-profile (default-to
        {
          total-sessions: u0,
          completed-sessions: u0,
          failed-sessions: u0,
          current-streak: u0,
          longest-streak: u0,
          total-focus-blocks: u0,
          total-stakes-earned: u0,
          total-stakes-lost: u0,
          active-session-id: none
        }
        (map-get? user-profiles { user: tx-sender })
      ))
    )
    ;; Validations
    (asserts! (is-none (get active-session-id user-profile)) err-session-active)
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)
    (asserts! (and (> duration-blocks u0) (<= duration-blocks max-session-duration)) err-invalid-duration)
    
    ;; Lock stake
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    ;; Create session
    (map-set focus-sessions
      { session-id: new-session-id }
      {
        user: tx-sender,
        stake-amount: stake-amount,
        start-block: stacks-block-height,
        duration-blocks: duration-blocks,
        status: "active",
        distractions-blocked: u0,
        completed-at: none
      }
    )
    
    ;; Update user profile
    (map-set user-profiles
      { user: tx-sender }
      (merge user-profile {
        total-sessions: (+ (get total-sessions user-profile) u1),
        active-session-id: (some new-session-id)
      })
    )
    
    (var-set session-counter new-session-id)
    (var-set total-stakes-locked (+ (var-get total-stakes-locked) stake-amount))
    
    (ok new-session-id)
  )
)

;; Block a distraction during active session
(define-public (block-distraction (session-id uint) (distraction-id uint))
  (let
    (
      (session (unwrap! (map-get? focus-sessions { session-id: session-id }) err-not-found))
      (distraction (unwrap! (map-get? distractions { distraction-id: distraction-id }) err-not-found))
      (user-distraction-stat (default-to
        { blocks-count: u0, last-blocked-at: u0 }
        (map-get? user-distraction-blocks { user: tx-sender, distraction-id: distraction-id })
      ))
    )
    ;; Validations
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-not-active)
    (asserts! (get active distraction) err-not-found)
    
    ;; Update session
    (map-set focus-sessions
      { session-id: session-id }
      (merge session {
        distractions-blocked: (+ (get distractions-blocked session) u1)
      })
    )
    
    ;; Update distraction stats
    (map-set distractions
      { distraction-id: distraction-id }
      (merge distraction {
        nullification-count: (+ (get nullification-count distraction) u1)
      })
    )
    
    ;; Update user distraction stats
    (map-set user-distraction-blocks
      { user: tx-sender, distraction-id: distraction-id }
      {
        blocks-count: (+ (get blocks-count user-distraction-stat) u1),
        last-blocked-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Complete a focus session successfully
(define-public (complete-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? focus-sessions { session-id: session-id }) err-not-found))
      (user-profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
      (end-block (+ (get start-block session) (get duration-blocks session)))
      (stake-amount (get stake-amount session))
      (bonus-amount (/ (* stake-amount u10) u100))
      (total-reward (+ stake-amount bonus-amount))
    )
    ;; Validations
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-not-active)
    (asserts! (>= stacks-block-height end-block) err-session-active)
    
    ;; Update session
    (map-set focus-sessions
      { session-id: session-id }
      (merge session {
        status: "completed",
        completed-at: (some stacks-block-height)
      })
    )
    
    ;; Calculate new streak
    (let
      (
        (new-streak (+ (get current-streak user-profile) u1))
        (new-longest-streak (if (> new-streak (get longest-streak user-profile))
          new-streak
          (get longest-streak user-profile)
        ))
      )
      ;; Update user profile
      (map-set user-profiles
        { user: tx-sender }
        (merge user-profile {
          completed-sessions: (+ (get completed-sessions user-profile) u1),
          current-streak: new-streak,
          longest-streak: new-longest-streak,
          total-focus-blocks: (+ (get total-focus-blocks user-profile) (get duration-blocks session)),
          total-stakes-earned: (+ (get total-stakes-earned user-profile) bonus-amount),
          active-session-id: none
        })
      )
    )
    
    ;; Return stake plus bonus
    (try! (as-contract (stx-transfer? total-reward tx-sender (get user session))))
    
    (var-set total-stakes-locked (- (var-get total-stakes-locked) stake-amount))
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) bonus-amount))
    
    (ok total-reward)
  )
)

;; Forfeit session (stake is lost)
(define-public (forfeit-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? focus-sessions { session-id: session-id }) err-not-found))
      (user-profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
      (stake-amount (get stake-amount session))
    )
    ;; Validations
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-not-active)
    
    ;; Update session
    (map-set focus-sessions
      { session-id: session-id }
      (merge session {
        status: "failed",
        completed-at: (some stacks-block-height)
      })
    )
    
    ;; Update user profile - reset streak
    (map-set user-profiles
      { user: tx-sender }
      (merge user-profile {
        failed-sessions: (+ (get failed-sessions user-profile) u1),
        current-streak: u0,
        total-stakes-lost: (+ (get total-stakes-lost user-profile) stake-amount),
        active-session-id: none
      })
    )
    
    (var-set total-stakes-locked (- (var-get total-stakes-locked) stake-amount))
    
    ;; Stake remains in contract (becomes reward pool)
    (ok true)
  )
)

;; Set nullification rule for a distraction
(define-public (set-nullification-rule (distraction-id uint) (auto-block bool) (stake-penalty-percent uint) (cooldown-blocks uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= stake-penalty-percent u100) err-invalid-amount)
    (asserts! (is-some (map-get? distractions { distraction-id: distraction-id })) err-not-found)
    
    (map-set nullification-rules
      { distraction-id: distraction-id }
      {
        auto-block: auto-block,
        stake-penalty-percent: stake-penalty-percent,
        cooldown-blocks: cooldown-blocks
      }
    )
    
    (ok true)
  )
)

;; Deactivate a distraction
(define-public (deactivate-distraction (distraction-id uint))
  (let
    (
      (distraction (unwrap! (map-get? distractions { distraction-id: distraction-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set distractions
      { distraction-id: distraction-id }
      (merge distraction { active: false })
    )
    
    (ok true)
  )
)

;; title: distraction-nullifier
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

