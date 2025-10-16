;; title: patrol-token
;; version: 1.0.0
;; summary: PATROL Token - Tokenized Community Security Patrol System
;; description: This contract manages PATROL tokens that incentivize community security
;;              activities. Community members earn tokens by participating in patrols
;;              and can stake them for governance and additional patrol rights.

;; traits
;;

;; token definitions
;; Define the PATROL fungible token
(define-fungible-token patrol-token)

;; constants
;; Contract administrator
(define-constant CONTRACT_ADMIN tx-sender)

;; Error constants
(define-constant ERR_ADMIN_ONLY (err u100))
(define-constant ERR_INSUFFICIENT_BALANCE (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_INVALID_RECIPIENT (err u103))
(define-constant ERR_TOKEN_TRANSFER_FAILED (err u104))
(define-constant ERR_UNAUTHORIZED (err u105))
(define-constant ERR_CONTRACT_NOT_INITIALIZED (err u106))
(define-constant ERR_ALREADY_INITIALIZED (err u107))

;; Maximum supply limit
(define-constant MAX_SUPPLY u1000000000) ;; 1 billion PATROL tokens max

;; Initial mint amount for admin
(define-constant INITIAL_ADMIN_MINT u100000) ;; 100k tokens for initial distribution

;; data vars
;; Track total token supply
(define-data-var total-supply uint u0)

;; Contract initialization status
(define-data-var contract-initialized bool false)

;; Track total burned tokens
(define-data-var total-burned uint u0)

;; Track total minted tokens
(define-data-var total-minted uint u0)

;; data maps
;; Track authorized minters (patrol-rewards contract and admin)
(define-map authorized-minters principal bool)

;; Track authorized burners
(define-map authorized-burners principal bool)

;; Track user transaction counts
(define-map user-tx-count principal uint)

;; Track user last activity
(define-map user-last-activity principal uint)

;; Store token metadata
(define-map token-metadata
  { key: (string-ascii 32) }
  { value: (string-ascii 256) }
)

;; Track user frozen status (for governance/penalty purposes)
(define-map user-frozen-status principal bool)

;; public functions
;; Initialize the contract (one-time setup)
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (asserts! (not (var-get contract-initialized)) ERR_ALREADY_INITIALIZED)
    
    ;; Set token metadata
    (map-set token-metadata { key: "name" } { value: "PATROL Token" })
    (map-set token-metadata { key: "symbol" } { value: "PATROL" })
    (map-set token-metadata { key: "decimals" } { value: "6" })
    (map-set token-metadata { key: "description" } { value: "Community security patrol incentive token" })
    
    ;; Authorize contract admin as initial minter and burner
    (map-set authorized-minters CONTRACT_ADMIN true)
    (map-set authorized-burners CONTRACT_ADMIN true)
    
    ;; Mint initial admin allocation
    (match (ft-mint? patrol-token INITIAL_ADMIN_MINT CONTRACT_ADMIN)
      success (begin
        (var-set total-supply INITIAL_ADMIN_MINT)
        (var-set total-minted INITIAL_ADMIN_MINT)
        (var-set contract-initialized true)
        (update-user-activity CONTRACT_ADMIN)
        (ok "Contract initialized successfully")
      )
      error ERR_TOKEN_TRANSFER_FAILED
    )
  )
)

;; Mint new tokens (only authorized minters)
(define-public (mint (amount uint) (recipient principal))
  (begin
    ;; Check contract is initialized
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Check minter authorization
    (asserts! (default-to false (map-get? authorized-minters tx-sender)) ERR_UNAUTHORIZED)
    
    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Check recipient is not frozen
    (asserts! (not (default-to false (map-get? user-frozen-status recipient))) ERR_INVALID_RECIPIENT)
    
    ;; Check supply limit
    (asserts! (<= (+ (var-get total-supply) amount) MAX_SUPPLY) (err u108))
    
    ;; Mint tokens
    (match (ft-mint? patrol-token amount recipient)
      success (begin
        ;; Update supply tracking
        (var-set total-supply (+ (var-get total-supply) amount))
        (var-set total-minted (+ (var-get total-minted) amount))
        
        ;; Update user activity
        (update-user-activity recipient)
        
        (ok amount)
      )
      error ERR_TOKEN_TRANSFER_FAILED
    )
  )
)

;; Transfer tokens between users
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    ;; Check contract is initialized
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Check sender authorization
    (asserts! (or (is-eq tx-sender sender) (is-eq tx-sender CONTRACT_ADMIN)) ERR_UNAUTHORIZED)
    
    ;; Check neither party is frozen
    (asserts! (not (default-to false (map-get? user-frozen-status sender))) ERR_UNAUTHORIZED)
    (asserts! (not (default-to false (map-get? user-frozen-status recipient))) ERR_INVALID_RECIPIENT)
    
    ;; Check sender balance
    (asserts! (>= (ft-get-balance patrol-token sender) amount) ERR_INSUFFICIENT_BALANCE)
    
    ;; Execute transfer
    (match (ft-transfer? patrol-token amount sender recipient)
      success (begin
        ;; Update user activities
        (update-user-activity sender)
        (update-user-activity recipient)
        
        (ok amount)
      )
      error ERR_TOKEN_TRANSFER_FAILED
    )
  )
)

;; Simple transfer function
(define-public (simple-transfer (amount uint) (recipient principal))
  (transfer amount tx-sender recipient none)
)

;; Burn tokens (reduce supply)
(define-public (burn (amount uint) (owner principal))
  (begin
    ;; Check contract is initialized
    (asserts! (var-get contract-initialized) ERR_CONTRACT_NOT_INITIALIZED)
    
    ;; Check burner authorization or owner permission
    (asserts! (or 
      (default-to false (map-get? authorized-burners tx-sender))
      (is-eq tx-sender owner)
      (is-eq tx-sender CONTRACT_ADMIN)
    ) ERR_UNAUTHORIZED)
    
    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Check balance
    (asserts! (>= (ft-get-balance patrol-token owner) amount) ERR_INSUFFICIENT_BALANCE)
    
    ;; Burn tokens
    (match (ft-burn? patrol-token amount owner)
      success (begin
        ;; Update supply tracking
        (var-set total-supply (- (var-get total-supply) amount))
        (var-set total-burned (+ (var-get total-burned) amount))
        
        ;; Update user activity
        (update-user-activity owner)
        
        (ok amount)
      )
      error ERR_TOKEN_TRANSFER_FAILED
    )
  )
)

;; Set minter authorization
(define-public (set-minter-authorization (minter principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (map-set authorized-minters minter authorized)
    (ok authorized)
  )
)

;; Set burner authorization
(define-public (set-burner-authorization (burner principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (map-set authorized-burners burner authorized)
    (ok authorized)
  )
)

;; Freeze/unfreeze user (admin only, for governance purposes)
(define-public (set-user-frozen-status (user principal) (frozen bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    (map-set user-frozen-status user frozen)
    (ok frozen)
  )
)

;; Emergency pause mechanism (freeze all users except admin)
(define-public (emergency-freeze-all (frozen bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_ADMIN_ONLY)
    ;; This is a placeholder - in reality you'd need to iterate through users
    ;; For demo purposes, we'll just signal the emergency state
    (ok frozen)
  )
)

;; read only functions
;; Get token balance
(define-read-only (get-balance (user principal))
  (ft-get-balance patrol-token user)
)

;; Get total supply
(define-read-only (get-total-supply)
  (var-get total-supply)
)

;; Get max supply
(define-read-only (get-max-supply)
  MAX_SUPPLY
)

;; Get total burned
(define-read-only (get-total-burned)
  (var-get total-burned)
)

;; Get total minted
(define-read-only (get-total-minted)
  (var-get total-minted)
)

;; Check if authorized minter
(define-read-only (is-authorized-minter (user principal))
  (default-to false (map-get? authorized-minters user))
)

;; Check if authorized burner
(define-read-only (is-authorized-burner (user principal))
  (default-to false (map-get? authorized-burners user))
)

;; Check if user is frozen
(define-read-only (is-user-frozen (user principal))
  (default-to false (map-get? user-frozen-status user))
)

;; Get contract admin
(define-read-only (get-contract-admin)
  CONTRACT_ADMIN
)

;; Get user transaction count
(define-read-only (get-user-tx-count (user principal))
  (default-to u0 (map-get? user-tx-count user))
)

;; Get user last activity
(define-read-only (get-user-last-activity (user principal))
  (default-to u0 (map-get? user-last-activity user))
)

;; Get token metadata
(define-read-only (get-token-metadata (key (string-ascii 32)))
  (map-get? token-metadata { key: key })
)

;; Get token name
(define-read-only (get-name)
  (unwrap-panic (get value (map-get? token-metadata { key: "name" })))
)

;; Get token symbol
(define-read-only (get-symbol)
  (unwrap-panic (get value (map-get? token-metadata { key: "symbol" })))
)

;; Get token decimals
(define-read-only (get-decimals)
  (unwrap-panic (get value (map-get? token-metadata { key: "decimals" })))
)

;; Check if contract is initialized
(define-read-only (is-initialized)
  (var-get contract-initialized)
)

;; Get token URI
(define-read-only (get-token-uri)
  (ok (some "https://patroldao.community/token-metadata"))
)

;; private functions
;; Update user activity tracking
(define-private (update-user-activity (user principal))
  (begin
    ;; Increment transaction count
    (map-set user-tx-count user (+ (default-to u0 (map-get? user-tx-count user)) u1))
    
    ;; Update last activity
    (map-set user-last-activity user stacks-block-height)
    
    true
  )
)

;; Validate principal address
(define-private (is-valid-principal (user principal))
  (not (is-eq user 'SP000000000000000000002Q6VF78))
)

;; Calculate percentage for utility functions
(define-private (calculate-percentage (amount uint) (percentage uint))
  (/ (* amount percentage) u100)
)
