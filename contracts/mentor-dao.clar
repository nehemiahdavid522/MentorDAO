;; title: MentorDAO - Verified Expert Network
;; version: 1.0.0
;; summary: A decentralized mentorship platform connecting verified experts with mentees
;; description: Smart contract for managing mentor registration, session booking, payments, and DAO governance

;; ===========================================
;; CONSTANTS
;; ===========================================

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_NOT_FOUND (err u1002))
(define-constant ERR_ALREADY_EXISTS (err u1003))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1004))
(define-constant ERR_INVALID_AMOUNT (err u1005))
(define-constant ERR_SESSION_NOT_AVAILABLE (err u1006))
(define-constant ERR_SESSION_ALREADY_COMPLETED (err u1007))
(define-constant ERR_INVALID_STATUS (err u1008))
(define-constant ERR_INSUFFICIENT_STAKE (err u1009))
(define-constant ERR_PROPOSAL_EXPIRED (err u1010))
(define-constant ERR_ALREADY_VOTED (err u1011))
(define-constant ERR_INVALID_RATING (err u1012))

;; Platform parameters
(define-constant MINIMUM_MENTOR_STAKE u1000000) ;; 1000 MDAO tokens (with 6 decimals)
(define-constant PLATFORM_FEE_BPS u500) ;; 5% platform fee (500 basis points)
(define-constant SESSION_TIMEOUT_BLOCKS u1008) ;; ~7 days in blocks
(define-constant PROPOSAL_VOTING_PERIOD u1440) ;; ~10 days in blocks
(define-constant MIN_GOVERNANCE_TOKENS u10000000) ;; 10,000 MDAO for proposal submission

;; Contract owner (for admin functions)
(define-constant CONTRACT_OWNER tx-sender)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Platform statistics
(define-data-var total-mentors uint u0)
(define-data-var total-sessions uint u0)
(define-data-var total-proposals uint u0)
(define-data-var platform-treasury uint u0)
(define-data-var platform-fee-rate uint PLATFORM_FEE_BPS)

;; Emergency controls
(define-data-var platform-paused bool false)

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Mentor profiles
(define-map mentors
  { mentor: principal }
  {
    is-verified: bool,
    stake-amount: uint,
    hourly-rate: uint,
    total-sessions: uint,
    total-earnings: uint,
    rating-sum: uint,
    rating-count: uint,
    expertise-areas: (string-ascii 200),
    bio: (string-ascii 500),
    is-active: bool,
    registered-at: uint
  }
)

;; Mentorship sessions
(define-map sessions
  { session-id: uint }
  {
    mentor: principal,
    mentee: principal,
    duration-hours: uint,
    total-amount: uint,
    platform-fee: uint,
    mentor-payout: uint,
    status: (string-ascii 20), ;; "booked", "completed", "cancelled", "disputed"
    booked-at: uint,
    completed-at: (optional uint),
    mentor-rating: (optional uint),
    mentee-rating: (optional uint),
    session-notes: (string-ascii 1000)
  }
)

;; DAO governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 1000),
    proposal-type: (string-ascii 50), ;; "fee-change", "parameter-update", "treasury-spend"
    votes-for: uint,
    votes-against: uint,
    status: (string-ascii 20), ;; "active", "passed", "rejected", "executed"
    created-at: uint,
    expires-at: uint,
    execution-data: (optional (buff 1024))
  }
)

;; Governance votes tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voting-power: uint }
)

;; User token balances (simple implementation)
(define-map token-balances
  { owner: principal }
  { balance: uint }
)

;; Session escrow (holds funds until session completion)
(define-map session-escrow
  { session-id: uint }
  { amount: uint, created-at: uint }
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Get next session ID
(define-private (get-next-session-id)
  (+ (var-get total-sessions) u1)
)

;; Get next proposal ID
(define-private (get-next-proposal-id)
  (+ (var-get total-proposals) u1)
)

;; Update mentor rating
(define-private (update-mentor-rating (mentor principal) (rating uint))
  (let (
    (mentor-data (unwrap! (map-get? mentors { mentor: mentor }) false))
    (new-rating-sum (+ (get rating-sum mentor-data) rating))
    (new-rating-count (+ (get rating-count mentor-data) u1))
  )
    (map-set mentors
      { mentor: mentor }
      (merge mentor-data {
        rating-sum: new-rating-sum,
        rating-count: new-rating-count
      })
    )
  )
)

;; Transfer tokens (simplified implementation)
(define-private (transfer-tokens (from principal) (to principal) (amount uint))
  (let (
    (from-balance (default-to u0 (get balance (map-get? token-balances { owner: from }))))
    (to-balance (default-to u0 (get balance (map-get? token-balances { owner: to }))))
  )
    (asserts! (>= from-balance amount) ERR_INSUFFICIENT_BALANCE)
    (map-set token-balances { owner: from } { balance: (- from-balance amount) })
    (map-set token-balances { owner: to } { balance: (+ to-balance amount) })
    (ok true)
  )
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get mentor profile
(define-read-only (get-mentor (mentor principal))
  (map-get? mentors { mentor: mentor })
)

;; Get session details
(define-read-only (get-session (session-id uint))
  (map-get? sessions { session-id: session-id })
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get user's vote on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get token balance
(define-read-only (get-token-balance (owner principal))
  (default-to u0 (get balance (map-get? token-balances { owner: owner })))
)

;; Calculate mentor's average rating
(define-read-only (get-mentor-rating (mentor principal))
  (match (map-get? mentors { mentor: mentor })
    mentor-data (if (> (get rating-count mentor-data) u0)
                   (ok (/ (get rating-sum mentor-data) (get rating-count mentor-data)))
                   (ok u0))
    ERR_NOT_FOUND
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-mentors: (var-get total-mentors),
    total-sessions: (var-get total-sessions),
    total-proposals: (var-get total-proposals),
    platform-treasury: (var-get platform-treasury),
    platform-fee-rate: (var-get platform-fee-rate),
    is-paused: (var-get platform-paused)
  }
)

;; Check if user can submit governance proposals
(define-read-only (can-propose (user principal))
  (>= (get-token-balance user) MIN_GOVERNANCE_TOKENS)
)

;; ===========================================
;; PUBLIC FUNCTIONS - MENTOR MANAGEMENT
;; ===========================================

;; Register as a mentor
(define-public (register-mentor (hourly-rate uint) (expertise-areas (string-ascii 200)) (bio (string-ascii 500)))
  (let (
    (caller tx-sender)
    (current-balance (get-token-balance caller))
  )
    ;; Check if platform is not paused
    (asserts! (not (var-get platform-paused)) ERR_UNAUTHORIZED)
    ;; Check if mentor doesn't already exist
    (asserts! (is-none (map-get? mentors { mentor: caller })) ERR_ALREADY_EXISTS)
    ;; Check sufficient stake
    (asserts! (>= current-balance MINIMUM_MENTOR_STAKE) ERR_INSUFFICIENT_STAKE)
    ;; Check valid rate
    (asserts! (> hourly-rate u0) ERR_INVALID_AMOUNT)
    
    ;; Transfer stake to contract
    (try! (transfer-tokens caller (as-contract tx-sender) MINIMUM_MENTOR_STAKE))
    
    ;; Create mentor profile
    (map-set mentors
      { mentor: caller }
      {
        is-verified: false, ;; Starts as unverified, requires DAO approval
        stake-amount: MINIMUM_MENTOR_STAKE,
        hourly-rate: hourly-rate,
        total-sessions: u0,
        total-earnings: u0,
        rating-sum: u0,
        rating-count: u0,
        expertise-areas: expertise-areas,
        bio: bio,
        is-active: true,
        registered-at: stacks-block-height
      }
    )
    
    ;; Update total mentors count
    (var-set total-mentors (+ (var-get total-mentors) u1))
    
    (ok true)
  )
)

;; Update mentor profile
(define-public (update-mentor-profile (hourly-rate uint) (expertise-areas (string-ascii 200)) (bio (string-ascii 500)) (is-active bool))
  (let (
    (caller tx-sender)
    (mentor-data (unwrap! (map-get? mentors { mentor: caller }) ERR_NOT_FOUND))
  )
    ;; Check valid rate
    (asserts! (> hourly-rate u0) ERR_INVALID_AMOUNT)
    
    ;; Update mentor profile
    (map-set mentors
      { mentor: caller }
      (merge mentor-data {
        hourly-rate: hourly-rate,
        expertise-areas: expertise-areas,
        bio: bio,
        is-active: is-active
      })
    )
    
    (ok true)
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS - SESSION MANAGEMENT
;; ===========================================

;; Book a mentorship session
(define-public (book-session (mentor principal) (duration-hours uint))
  (let (
    (caller tx-sender)
    (session-id (get-next-session-id))
    (mentor-data (unwrap! (map-get? mentors { mentor: mentor }) ERR_NOT_FOUND))
    (total-cost (* (get hourly-rate mentor-data) duration-hours))
    (platform-fee (calculate-platform-fee total-cost))
    (mentor-payout (- total-cost platform-fee))
  )
    ;; Validation checks
    (asserts! (not (var-get platform-paused)) ERR_UNAUTHORIZED)
    (asserts! (get is-verified mentor-data) ERR_UNAUTHORIZED)
    (asserts! (get is-active mentor-data) ERR_SESSION_NOT_AVAILABLE)
    (asserts! (> duration-hours u0) ERR_INVALID_AMOUNT)
    (asserts! (not (is-eq caller mentor)) ERR_UNAUTHORIZED)
    
    ;; Check mentee has sufficient balance
    (asserts! (>= (get-token-balance caller) total-cost) ERR_INSUFFICIENT_BALANCE)
    
    ;; Transfer payment to escrow
    (try! (transfer-tokens caller (as-contract tx-sender) total-cost))
    
    ;; Create session record
    (map-set sessions
      { session-id: session-id }
      {
        mentor: mentor,
        mentee: caller,
        duration-hours: duration-hours,
        total-amount: total-cost,
        platform-fee: platform-fee,
        mentor-payout: mentor-payout,
        status: "booked",
        booked-at: stacks-block-height,
        completed-at: none,
        mentor-rating: none,
        mentee-rating: none,
        session-notes: ""
      }
    )
    
    ;; Store in escrow map
    (map-set session-escrow
      { session-id: session-id }
      { amount: total-cost, created-at: stacks-block-height }
    )
    
    ;; Update session counter
    (var-set total-sessions session-id)
    
    (ok session-id)
  )
)

;; Complete a session (can be called by mentor or mentee)
(define-public (complete-session (session-id uint) (rating uint) (notes (string-ascii 1000)))
  (let (
    (caller tx-sender)
    (session-data (unwrap! (map-get? sessions { session-id: session-id }) ERR_NOT_FOUND))
    (is-mentor (is-eq caller (get mentor session-data)))
    (is-mentee (is-eq caller (get mentee session-data)))
  )
    ;; Validation checks
    (asserts! (or is-mentor is-mentee) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status session-data) "booked") ERR_SESSION_ALREADY_COMPLETED)
    (asserts! (<= rating u5) ERR_INVALID_RATING) ;; Rating scale 1-5
    (asserts! (> rating u0) ERR_INVALID_RATING)
    
    ;; Process payment release
    (let (
      (mentor (get mentor session-data))
      (platform-fee (get platform-fee session-data))
      (mentor-payout (get mentor-payout session-data))
      (mentor-data (unwrap! (map-get? mentors { mentor: mentor }) ERR_NOT_FOUND))
    )
      ;; Transfer mentor payout
      (try! (transfer-tokens (as-contract tx-sender) mentor mentor-payout))
      
      ;; Add platform fee to treasury
      (var-set platform-treasury (+ (var-get platform-treasury) platform-fee))
      
      ;; Update mentor statistics
      (map-set mentors
        { mentor: mentor }
        (merge mentor-data {
          total-sessions: (+ (get total-sessions mentor-data) u1),
          total-earnings: (+ (get total-earnings mentor-data) mentor-payout)
        })
      )
      
      ;; Update session with completion data
      (map-set sessions
        { session-id: session-id }
        (merge session-data {
          status: "completed",
          completed-at: (some stacks-block-height),
          mentor-rating: (if is-mentee (some rating) (get mentor-rating session-data)),
          mentee-rating: (if is-mentor (some rating) (get mentee-rating session-data)),
          session-notes: notes
        })
      )
      
      ;; Update mentor rating if rated by mentee
      (if is-mentee
        (update-mentor-rating mentor rating)
        true
      )
      
      ;; Remove from escrow
      (map-delete session-escrow { session-id: session-id })
      
      (ok true)
    )
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS - DAO GOVERNANCE
;; ===========================================

;; Submit a governance proposal
(define-public (submit-proposal (title (string-ascii 100)) (description (string-ascii 1000)) (proposal-type (string-ascii 50)))
  (let (
    (caller tx-sender)
    (proposal-id (get-next-proposal-id))
    (expires-at (+ stacks-block-height PROPOSAL_VOTING_PERIOD))
  )
    ;; Check governance token requirement
    (asserts! (can-propose caller) ERR_INSUFFICIENT_BALANCE)
    (asserts! (not (var-get platform-paused)) ERR_UNAUTHORIZED)
    
    ;; Create proposal
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: caller,
        title: title,
        description: description,
        proposal-type: proposal-type,
        votes-for: u0,
        votes-against: u0,
        status: "active",
        created-at: stacks-block-height,
        expires-at: expires-at,
        execution-data: none
      }
    )
    
    ;; Update proposal counter
    (var-set total-proposals proposal-id)
    
    (ok proposal-id)
  )
)

;; Vote on a governance proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (caller tx-sender)
    (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_NOT_FOUND))
    (voting-power (get-token-balance caller))
  )
    ;; Validation checks
    (asserts! (> voting-power u0) ERR_INSUFFICIENT_BALANCE)
    (asserts! (is-eq (get status proposal-data) "active") ERR_INVALID_STATUS)
    (asserts! (<= stacks-block-height (get expires-at proposal-data)) ERR_PROPOSAL_EXPIRED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) ERR_ALREADY_VOTED)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: caller }
      { vote: vote-for, voting-power: voting-power }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal-data {
        votes-for: (if vote-for 
                     (+ (get votes-for proposal-data) voting-power)
                     (get votes-for proposal-data)),
        votes-against: (if vote-for 
                         (get votes-against proposal-data)
                         (+ (get votes-against proposal-data) voting-power))
      })
    )
    
    (ok true)
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS - ADMIN
;; ===========================================

;; Verify a mentor (admin function)
(define-public (verify-mentor (mentor principal))
  (let (
    (caller tx-sender)
    (mentor-data (unwrap! (map-get? mentors { mentor: mentor }) ERR_NOT_FOUND))
  )
    ;; Only contract owner can verify mentors initially
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Update mentor verification status
    (map-set mentors
      { mentor: mentor }
      (merge mentor-data { is-verified: true })
    )
    
    (ok true)
  )
)

;; Emergency pause (admin function)
(define-public (toggle-platform-pause)
  (let ((caller tx-sender))
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set platform-paused (not (var-get platform-paused)))
    (ok (var-get platform-paused))
  )
)

;; Initialize token balances for testing
(define-public (mint-tokens (recipient principal) (amount uint))
  (let ((caller tx-sender))
    ;; Only contract owner can mint (for testing purposes)
    (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (let ((current-balance (get-token-balance recipient)))
      (map-set token-balances
        { owner: recipient }
        { balance: (+ current-balance amount) }
      )
      (ok true)
    )
  )
)
