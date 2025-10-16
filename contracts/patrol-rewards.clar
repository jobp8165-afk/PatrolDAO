;; title: patrol-rewards
;; version: 1.0.0
;; summary: PatrolDAO Rewards System - Community Security Patrol Staking and Rewards
;; description: This contract manages patrol activities, staking, rewards distribution,
;;              and governance for the PatrolDAO community security system.
;;              No cross-contract calls - operates independently with internal token logic.

;; traits
;;

;; token definitions
;; Internal token tracking (simulates PATROL token without cross-contract calls)

;; constants
;; Contract administrator
(define-constant CONTRACT_ADMIN tx-sender)

;; Error constants
(define-constant ERR_ADMIN_ONLY (err u200))
(define-constant ERR_INSUFFICIENT_STAKE (err u201))
(define-constant ERR_INVALID_AMOUNT (err u202))
(define-constant ERR_USER_NOT_STAKED (err u203))
(define-constant ERR_ALREADY_STAKED (err u204))
(define-constant ERR_COOLDOWN_ACTIVE (err u205))
(define-constant ERR_INVALID_PATROL (err u206))
(define-constant ERR_UNAUTHORIZED (err u207))
(define-constant ERR_CONTRACT_NOT_INITIALIZED (err u208))
(define-constant ERR_SLASHING_FAILED (err u209))
(define-constant ERR_INVALID_DURATION (err u210))

;; Staking and reward constants
(define-constant MIN_STAKE_AMOUNT u500)      ;; 500 PATROL minimum stake
(define-constant BASE_PATROL_REWARD u10)     ;; 10 PATROL per hour
(define-constant NIGHT_PATROL_BONUS u5)      ;; +5 PATROL for night patrols
(define-constant INCIDENT_RESPONSE_BONUS u15) ;; +15 PATROL for incident response
(define-constant MAX_SLASH_PERCENTAGE u20)   ;; Maximum 20% slashing

;; Time constants (in blocks)
(define-constant UNSTAKE_COOLDOWN u1008)     ;; ~7 days in blocks
(define-constant MIN_PATROL_DURATION u6)     ;; Minimum 6 blocks patrol duration
(define-constant MAX_PATROL_DURATION u144)   ;; Maximum 144 blocks (1 day)

;; Governance constants
(define-constant PROPOSAL_VOTING_PERIOD u2016) ;; ~14 days in blocks
(define-constant MIN_VOTES_REQUIRED u3)         ;; Minimum votes for proposal to pass

;; data vars
;; Contract initialization status
(define-data-var contract-initialized bool false)

;; Total staked tokens in the system
(define-data-var total-staked uint u0)

;; Total rewards distributed
(define-data-var total-rewards-distributed uint u0)

;; Total patrols completed
(define-data-var total-patrols-completed uint u0)

;; Total tokens slashed
(define-data-var total-tokens-slashed uint u0)

;; Next proposal ID
(define-data-var next-proposal-id uint u1)

;; Global patrol multiplier (can be adjusted by governance)
(define-data-var global-patrol-multiplier uint u100) ;; 100 = 1.0x multiplier

;; data maps
;; User staking information
(define-map user-stakes
  principal
  {
    staked-amount: uint,
    stake-block: uint,
    unstake-requested-block: (optional uint),
    total-patrols: uint,
    total-rewards: uint,
    reputation-score: uint,
    is-active: bool
  }
)

;; Patrol records
(define-map patrol-records
  { user: principal, patrol-id: uint }
  {
    start-block: uint,
    end-block: uint,
    duration: uint,
    patrol-type: (string-ascii 32), ;; "basic", "night", "incident"
    location: (string-ascii 128),
    description: (string-ascii 256),
    reward-amount: uint,
    verified: bool,
    verification-block: (optional uint)
  }
)

;; User patrol counters
(define-map user-patrol-counters
  principal
  uint ;; next patrol ID for this user
)

;; Governance proposals
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 128),
    description: (string-ascii 512),
    proposal-type: (string-ascii 32), ;; "reward-rate", "staking", "slashing"
    target-value: uint,
    votes-for: uint,
    votes-against: uint,
    voting-end-block: uint,
    executed: bool,
    created-block: uint
  }
)

;; User votes on proposals
(define-map user-votes
  { user: principal, proposal-id: uint }
  { vote: bool, voting-power: uint }
)

;; Slashing records
(define-map slashing-records
  { user: principal, slash-id: uint }
  {
    slashed-amount: uint,
    reason: (string-ascii 256),
    slash-block: uint,
    slasher: principal
  }
)

;; User slash counters
(define-map user-slash-counters
  principal
  uint
)

;; Internal token balances (simulates PATROL tokens without cross-contract calls)
(define-map internal-token-balances
  principal
  uint
)

;; public functions
;; Initialize the contract
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (asserts! (not (var-get contract-initialized)) (err u211))
    
    ;; Initialize admin with some tokens for testing
    (map-set internal-token-balances CONTRACT_ADMIN u10000)
    
    (var-set contract-initialized true)
    (ok "Patrol rewards contract initialized")
  )
)

;; Stake tokens to participate in patrol system
(define-public (stake-for-patrol (amount uint))
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    (asserts! (>= amount MIN_STAKE_AMOUNT) ERR_INSUFFICIENT_STAKE)
    
    ;; Check user has enough internal tokens
    (let ((user-balance (default-to u0 (map-get? internal-token-balances tx-sender))))
      (asserts! (>= user-balance amount) ERR_INSUFFICIENT_STAKE)
      
      ;; Check user isn't already staked
      (asserts! (is-none (map-get? user-stakes tx-sender)) ERR_ALREADY_STAKED)
      
      ;; Deduct tokens from user balance
      (map-set internal-token-balances tx-sender (- user-balance amount))
      
      ;; Create stake record
      (map-set user-stakes tx-sender {
        staked-amount: amount,
        stake-block: stacks-block-height,
        unstake-requested-block: none,
        total-patrols: u0,
        total-rewards: u0,
        reputation-score: u100, ;; Start with neutral reputation
        is-active: true
      })
      
      ;; Initialize patrol counter
      (map-set user-patrol-counters tx-sender u1)
      
      ;; Update total staked
      (var-set total-staked (+ (var-get total-staked) amount))
      
      (ok amount)
    )
  )
)

;; Log patrol completion
(define-public (log-patrol-completion 
    (duration uint) 
    (patrol-type (string-ascii 32))
    (location (string-ascii 128))
    (description (string-ascii 256))
  )
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Validate patrol duration
    (asserts! (and (>= duration MIN_PATROL_DURATION) (<= duration MAX_PATROL_DURATION)) ERR_INVALID_DURATION)
    
    ;; Check user is staked and active
    (match (map-get? user-stakes tx-sender)
      stake-info (begin
        (asserts! (get is-active stake-info) ERR_USER_NOT_STAKED)
        
        (let ((patrol-id (default-to u1 (map-get? user-patrol-counters tx-sender)))
              (start-block (- stacks-block-height duration))
              (reward-amount (calculate-patrol-reward duration patrol-type)))
          
          ;; Record the patrol
          (map-set patrol-records { user: tx-sender, patrol-id: patrol-id } {
            start-block: start-block,
            end-block: stacks-block-height,
            duration: duration,
            patrol-type: patrol-type,
            location: location,
            description: description,
            reward-amount: reward-amount,
            verified: false,
            verification-block: none
          })
          
          ;; Update user stats
          (map-set user-stakes tx-sender 
            (merge stake-info {
              total-patrols: (+ (get total-patrols stake-info) u1),
              total-rewards: (+ (get total-rewards stake-info) reward-amount)
            })
          )
          
          ;; Increment patrol counter
          (map-set user-patrol-counters tx-sender (+ patrol-id u1))
          
          ;; Award tokens to user
          (let ((current-balance (default-to u0 (map-get? internal-token-balances tx-sender))))
            (map-set internal-token-balances tx-sender (+ current-balance reward-amount))
          )
          
          ;; Update global stats
          (var-set total-patrols-completed (+ (var-get total-patrols-completed) u1))
          (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
          
          (ok patrol-id)
        )
      )
      ERR_USER_NOT_STAKED
    )
  )
)

;; Request unstaking (starts cooldown period)
(define-public (request-unstake)
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    (match (map-get? user-stakes tx-sender)
      stake-info (begin
        (asserts! (get is-active stake-info) ERR_USER_NOT_STAKED)
        (asserts! (is-none (get unstake-requested-block stake-info)) ERR_COOLDOWN_ACTIVE)
        
        ;; Set unstake request block
        (map-set user-stakes tx-sender 
          (merge stake-info {
            unstake-requested-block: (some stacks-block-height),
            is-active: false
          })
        )
        
        (ok stacks-block-height)
      )
      ERR_USER_NOT_STAKED
    )
  )
)

;; Complete unstaking after cooldown
(define-public (complete-unstake)
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    (match (map-get? user-stakes tx-sender)
      stake-info (begin
        (match (get unstake-requested-block stake-info)
          unstake-block (begin
            ;; Check cooldown period has passed
            (asserts! (>= stacks-block-height (+ unstake-block UNSTAKE_COOLDOWN)) ERR_COOLDOWN_ACTIVE)
            
            (let ((stake-amount (get staked-amount stake-info)))
              ;; Return staked tokens to user
              (let ((current-balance (default-to u0 (map-get? internal-token-balances tx-sender))))
                (map-set internal-token-balances tx-sender (+ current-balance stake-amount))
              )
              
              ;; Remove stake record
              (map-delete user-stakes tx-sender)
              
              ;; Update total staked
              (var-set total-staked (- (var-get total-staked) stake-amount))
              
              (ok stake-amount)
            )
          )
          ERR_COOLDOWN_ACTIVE
        )
      )
      ERR_USER_NOT_STAKED
    )
  )
)

;; Slash staker for misconduct (admin only)
(define-public (slash-staker (user principal) (slash-percentage uint) (reason (string-ascii 256)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (asserts! (<= slash-percentage MAX_SLASH_PERCENTAGE) ERR_INVALID_AMOUNT)
    
    (match (map-get? user-stakes user)
      stake-info (begin
        (let ((slash-amount (/ (* (get staked-amount stake-info) slash-percentage) u100))
              (slash-id (default-to u1 (map-get? user-slash-counters user))))
          
          ;; Record slashing
          (map-set slashing-records { user: user, slash-id: slash-id } {
            slashed-amount: slash-amount,
            reason: reason,
            slash-block: stacks-block-height,
            slasher: tx-sender
          })
          
          ;; Update slash counter
          (map-set user-slash-counters user (+ slash-id u1))
          
          ;; Reduce user's stake
          (map-set user-stakes user 
            (merge stake-info {
              staked-amount: (- (get staked-amount stake-info) slash-amount),
              reputation-score: (if (> (get reputation-score stake-info) slash-percentage)
                                  (- (get reputation-score stake-info) slash-percentage)
                                  u0)
            })
          )
          
          ;; Update global stats
          (var-set total-tokens-slashed (+ (var-get total-tokens-slashed) slash-amount))
          (var-set total-staked (- (var-get total-staked) slash-amount))
          
          (ok slash-amount)
        )
      )
      ERR_USER_NOT_STAKED
    )
  )
)

;; Create governance proposal
(define-public (create-proposal 
    (title (string-ascii 128))
    (description (string-ascii 512))
    (proposal-type (string-ascii 32))
    (target-value uint)
  )
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Check proposer is staked
    (asserts! (is-some (map-get? user-stakes tx-sender)) ERR_USER_NOT_STAKED)
    
    (let ((proposal-id (var-get next-proposal-id)))
      ;; Create proposal
      (map-set proposals proposal-id {
        proposer: tx-sender,
        title: title,
        description: description,
        proposal-type: proposal-type,
        target-value: target-value,
        votes-for: u0,
        votes-against: u0,
        voting-end-block: (+ stacks-block-height PROPOSAL_VOTING_PERIOD),
        executed: false,
        created-block: stacks-block-height
      })
      
      ;; Increment next proposal ID
      (var-set next-proposal-id (+ proposal-id u1))
      
      (ok proposal-id)
    )
  )
)

;; Vote on proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (begin
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Check user is staked
    (match (map-get? user-stakes tx-sender)
      stake-info (begin
        (let ((voting-power (get staked-amount stake-info)))
          ;; Check proposal exists and voting period is active
          (match (map-get? proposals proposal-id)
            proposal (begin
              (asserts! (< stacks-block-height (get voting-end-block proposal)) (err u212))
              (asserts! (not (get executed proposal)) (err u213))
              
              ;; Record vote
              (map-set user-votes { user: tx-sender, proposal-id: proposal-id } {
                vote: vote,
                voting-power: voting-power
              })
              
              ;; Update proposal vote counts
              (map-set proposals proposal-id
                (if vote
                  (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
                  (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
                )
              )
              
              (ok voting-power)
            )
            (err u214) ;; Proposal not found
          )
        )
      )
      ERR_USER_NOT_STAKED
    )
  )
)

;; read only functions
;; Get user stake information
(define-read-only (get-user-stake (user principal))
  (map-get? user-stakes user)
)

;; Get patrol record
(define-read-only (get-patrol-record (user principal) (patrol-id uint))
  (map-get? patrol-records { user: user, patrol-id: patrol-id })
)

;; Get user's next patrol ID
(define-read-only (get-user-next-patrol-id (user principal))
  (default-to u1 (map-get? user-patrol-counters user))
)

;; Get internal token balance
(define-read-only (get-internal-balance (user principal))
  (default-to u0 (map-get? internal-token-balances user))
)

;; Get total staked amount
(define-read-only (get-total-staked)
  (var-get total-staked)
)

;; Get total rewards distributed
(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

;; Get total patrols completed
(define-read-only (get-total-patrols-completed)
  (var-get total-patrols-completed)
)

;; Get proposal information
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get user vote on proposal
(define-read-only (get-user-vote (user principal) (proposal-id uint))
  (map-get? user-votes { user: user, proposal-id: proposal-id })
)

;; Get slashing record
(define-read-only (get-slashing-record (user principal) (slash-id uint))
  (map-get? slashing-records { user: user, slash-id: slash-id })
)

;; Check if user can unstake
(define-read-only (can-complete-unstake (user principal))
  (match (map-get? user-stakes user)
    stake-info (match (get unstake-requested-block stake-info)
      unstake-block (>= stacks-block-height (+ unstake-block UNSTAKE_COOLDOWN))
      false
    )
    false
  )
)

;; Calculate patrol reward
(define-read-only (calculate-patrol-reward (duration uint) (patrol-type (string-ascii 32)))
  (let ((base-reward (* (/ duration u6) BASE_PATROL_REWARD))) ;; 6 blocks = 1 "hour" for calculation
    (let ((type-bonus (if (is-eq patrol-type "night")
                        NIGHT_PATROL_BONUS
                        (if (is-eq patrol-type "incident")
                          INCIDENT_RESPONSE_BONUS
                          u0))))
      (let ((multiplier (var-get global-patrol-multiplier)))
        (/ (* (+ base-reward type-bonus) multiplier) u100)
      )
    )
  )
)

;; Get contract admin
(define-read-only (get-contract-admin)
  CONTRACT_ADMIN
)

;; private functions
;; Validate patrol type
(define-private (is-valid-patrol-type (patrol-type (string-ascii 32)))
  (or 
    (is-eq patrol-type "basic")
    (or 
      (is-eq patrol-type "night")
      (is-eq patrol-type "incident")
    )
  )
)
