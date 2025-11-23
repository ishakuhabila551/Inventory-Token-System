(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-tokens (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-quantity (err u105))
(define-constant err-item-not-transferable (err u106))
(define-constant err-insufficient-staked (err u107))
(define-constant err-staking-not-active (err u108))
(define-constant err-nothing-staked (err u109))

(define-data-var next-item-id uint u1)
(define-data-var next-token-id uint u1)
(define-data-var next-stake-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var global-reward-rate uint u10)
(define-data-var staking-enabled bool true)

(define-map items
    { item-id: uint }
    {
        name: (string-ascii 64),
        description: (string-ascii 256),
        owner: principal,
        token-supply: uint,
        max-supply: uint,
        created-at: uint,
        transferable: bool,
        price-per-token: uint,
    }
)

(define-map tokens
    { token-id: uint }
    {
        item-id: uint,
        owner: principal,
        quantity: uint,
        acquired-at: uint,
        serial-number: uint,
    }
)

(define-map user-item-tokens
    {
        user: principal,
        item-id: uint,
    }
    { total-quantity: uint }
)

(define-map authorized-operators
    {
        owner: principal,
        operator: principal,
    }
    { authorized: bool }
)

(define-map item-metadata
    { item-id: uint }
    {
        category: (string-ascii 32),
        rarity: (string-ascii 16),
        attributes: (string-ascii 512),
    }
)

(define-map staking-positions
    { stake-id: uint }
    {
        user: principal,
        item-id: uint,
        quantity: uint,
        staked-at: uint,
        last-reward-claim: uint,
        reward-rate: uint,
        is-active: bool,
    }
)

(define-map user-stakes
    {
        user: principal,
        item-id: uint,
    }
    {
        total-staked: uint,
        active-stakes: uint,
        total-rewards: uint,
    }
)

(define-map item-staking-pools
    { item-id: uint }
    {
        total-staked: uint,
        reward-multiplier: uint,
        min-stake-duration: uint,
        active-stakers: uint,
    }
)

(define-read-only (get-item (item-id uint))
    (map-get? items { item-id: item-id })
)

(define-read-only (get-token (token-id uint))
    (map-get? tokens { token-id: token-id })
)

(define-read-only (get-user-tokens
        (user principal)
        (item-id uint)
    )
    (default-to { total-quantity: u0 }
        (map-get? user-item-tokens {
            user: user,
            item-id: item-id,
        })
    )
)

(define-read-only (get-item-metadata (item-id uint))
    (map-get? item-metadata { item-id: item-id })
)

(define-read-only (get-staking-position (stake-id uint))
    (map-get? staking-positions { stake-id: stake-id })
)

(define-read-only (get-user-stake-info
        (user principal)
        (item-id uint)
    )
    (default-to {
        total-staked: u0,
        active-stakes: u0,
        total-rewards: u0,
    }
        (map-get? user-stakes {
            user: user,
            item-id: item-id,
        })
    )
)

(define-read-only (get-staking-pool (item-id uint))
    (default-to {
        total-staked: u0,
        reward-multiplier: u100,
        min-stake-duration: u144,
        active-stakers: u0,
    }
        (map-get? item-staking-pools { item-id: item-id })
    )
)

(define-read-only (is-authorized-operator
        (owner principal)
        (operator principal)
    )
    (default-to false
        (get authorized
            (map-get? authorized-operators {
                owner: owner,
                operator: operator,
            })
        ))
)

(define-read-only (get-contract-info)
    {
        next-item-id: (var-get next-item-id),
        next-token-id: (var-get next-token-id),
        contract-paused: (var-get contract-paused),
        owner: contract-owner,
    }
)

(define-private (is-owner-or-operator
        (item-owner principal)
        (caller principal)
    )
    (or
        (is-eq caller item-owner)
        (is-authorized-operator item-owner caller)
    )
)

(define-private (calculate-staking-rewards
        (quantity uint)
        (staked-duration uint)
        (reward-rate uint)
        (pool-multiplier uint)
    )
    (let (
            (base-reward (* quantity staked-duration))
            (rate-adjusted (* base-reward reward-rate))
            (pool-adjusted (* rate-adjusted pool-multiplier))
        )
        (/ pool-adjusted u10000)
    )
)

(define-private (update-staking-pool
        (item-id uint)
        (quantity-change int)
        (staker-change int)
    )
    (let (
            (current-pool (get-staking-pool item-id))
            (new-total (if (>= quantity-change 0)
                (+ (get total-staked current-pool) (to-uint quantity-change))
                (- (get total-staked current-pool)
                    (to-uint (* quantity-change -1))
                )
            ))
            (new-stakers (if (>= staker-change 0)
                (+ (get active-stakers current-pool) (to-uint staker-change))
                (- (get active-stakers current-pool)
                    (to-uint (* staker-change -1))
                )
            ))
        )
        (map-set item-staking-pools { item-id: item-id }
            (merge current-pool {
                total-staked: new-total,
                active-stakers: new-stakers,
            })
        )
        true
    )
)

(define-public (create-item
        (name (string-ascii 64))
        (description (string-ascii 256))
        (max-supply uint)
        (transferable bool)
        (price-per-token uint)
        (category (string-ascii 32))
        (rarity (string-ascii 16))
        (attributes (string-ascii 512))
    )
    (let (
            (current-item-id (var-get next-item-id))
            (current-block u0)
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (> max-supply u0) err-invalid-quantity)

        (map-set items { item-id: current-item-id } {
            name: name,
            description: description,
            owner: tx-sender,
            token-supply: u0,
            max-supply: max-supply,
            created-at: current-block,
            transferable: transferable,
            price-per-token: price-per-token,
        })

        (map-set item-metadata { item-id: current-item-id } {
            category: category,
            rarity: rarity,
            attributes: attributes,
        })

        (var-set next-item-id (+ current-item-id u1))
        (ok current-item-id)
    )
)

(define-public (mint-tokens
        (item-id uint)
        (quantity uint)
        (recipient principal)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (current-supply (get token-supply item-data))
            (max-supply (get max-supply item-data))
            (item-owner (get owner item-data))
            (current-token-id (var-get next-token-id))
            (current-block u0)
            (user-tokens (get-user-tokens recipient item-id))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator item-owner tx-sender) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-quantity)
        (asserts! (<= (+ current-supply quantity) max-supply)
            err-insufficient-tokens
        )

        (map-set tokens { token-id: current-token-id } {
            item-id: item-id,
            owner: recipient,
            quantity: quantity,
            acquired-at: current-block,
            serial-number: (+ current-supply u1),
        })

        (map-set items { item-id: item-id }
            (merge item-data { token-supply: (+ current-supply quantity) })
        )

        (map-set user-item-tokens {
            user: recipient,
            item-id: item-id,
        } { total-quantity: (+ (get total-quantity user-tokens) quantity) }
        )

        (var-set next-token-id (+ current-token-id u1))
        (ok current-token-id)
    )
)

(define-public (transfer-tokens
        (token-id uint)
        (new-owner principal)
        (quantity uint)
    )
    (let (
            (token-data (unwrap! (get-token token-id) err-not-found))
            (token-owner (get owner token-data))
            (token-quantity (get quantity token-data))
            (item-id (get item-id token-data))
            (item-data (unwrap! (get-item item-id) err-not-found))
            (sender-tokens (get-user-tokens tx-sender item-id))
            (recipient-tokens (get-user-tokens new-owner item-id))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (get transferable item-data) err-item-not-transferable)
        (asserts! (is-owner-or-operator token-owner tx-sender) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-quantity)
        (asserts! (<= quantity token-quantity) err-insufficient-tokens)

        (if (is-eq quantity token-quantity)
            (begin
                (map-set tokens { token-id: token-id }
                    (merge token-data { owner: new-owner })
                )

                (map-set user-item-tokens {
                    user: tx-sender,
                    item-id: item-id,
                } { total-quantity: (- (get total-quantity sender-tokens) quantity) }
                )

                (map-set user-item-tokens {
                    user: new-owner,
                    item-id: item-id,
                } { total-quantity: (+ (get total-quantity recipient-tokens) quantity) }
                )

                (ok token-id)
            )
            (begin
                (let (
                        (new-token-id (var-get next-token-id))
                        (current-block u0)
                    )
                    (map-set tokens { token-id: token-id }
                        (merge token-data { quantity: (- token-quantity quantity) })
                    )

                    (map-set tokens { token-id: new-token-id } {
                        item-id: item-id,
                        owner: new-owner,
                        quantity: quantity,
                        acquired-at: current-block,
                        serial-number: (get serial-number token-data),
                    })

                    (map-set user-item-tokens {
                        user: tx-sender,
                        item-id: item-id,
                    } { total-quantity: (- (get total-quantity sender-tokens) quantity) }
                    )

                    (map-set user-item-tokens {
                        user: new-owner,
                        item-id: item-id,
                    } { total-quantity: (+ (get total-quantity recipient-tokens) quantity) }
                    )

                    (var-set next-token-id (+ new-token-id u1))
                    (ok new-token-id)
                )
            )
        )
    )
)

(define-public (burn-tokens
        (token-id uint)
        (quantity uint)
    )
    (let (
            (token-data (unwrap! (get-token token-id) err-not-found))
            (token-owner (get owner token-data))
            (token-quantity (get quantity token-data))
            (item-id (get item-id token-data))
            (item-data (unwrap! (get-item item-id) err-not-found))
            (user-tokens (get-user-tokens tx-sender item-id))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator token-owner tx-sender) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-quantity)
        (asserts! (<= quantity token-quantity) err-insufficient-tokens)

        (if (is-eq quantity token-quantity)
            (begin
                (map-delete tokens { token-id: token-id })

                (map-set user-item-tokens {
                    user: tx-sender,
                    item-id: item-id,
                } { total-quantity: (- (get total-quantity user-tokens) quantity) }
                )

                (map-set items { item-id: item-id }
                    (merge item-data { token-supply: (- (get token-supply item-data) quantity) })
                )

                (ok true)
            )
            (begin
                (map-set tokens { token-id: token-id }
                    (merge token-data { quantity: (- token-quantity quantity) })
                )

                (map-set user-item-tokens {
                    user: tx-sender,
                    item-id: item-id,
                } { total-quantity: (- (get total-quantity user-tokens) quantity) }
                )

                (map-set items { item-id: item-id }
                    (merge item-data { token-supply: (- (get token-supply item-data) quantity) })
                )

                (ok true)
            )
        )
    )
)

(define-public (set-operator
        (operator principal)
        (authorized bool)
    )
    (begin
        (map-set authorized-operators {
            owner: tx-sender,
            operator: operator,
        } { authorized: authorized }
        )
        (ok authorized)
    )
)

(define-public (update-item-price
        (item-id uint)
        (new-price uint)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (item-owner (get owner item-data))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator item-owner tx-sender) err-unauthorized)

        (map-set items { item-id: item-id }
            (merge item-data { price-per-token: new-price })
        )
        (ok new-price)
    )
)

(define-public (update-item-transferable
        (item-id uint)
        (transferable bool)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (item-owner (get owner item-data))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator item-owner tx-sender) err-unauthorized)

        (map-set items { item-id: item-id }
            (merge item-data { transferable: transferable })
        )
        (ok transferable)
    )
)

(define-public (batch-mint
        (item-id uint)
        (recipient principal)
        (quantity uint)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (item-owner (get owner item-data))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator item-owner tx-sender) err-unauthorized)

        (mint-tokens item-id quantity recipient)
    )
)

(define-public (get-tokens-by-owner
        (owner principal)
        (limit uint)
    )
    (ok (filter-tokens-by-owner owner limit))
)

(define-private (filter-tokens-by-owner
        (owner principal)
        (limit uint)
    )
    (let ((token-ids (generate-token-id-list (var-get next-token-id))))
        (fold check-token-ownership token-ids (list))
    )
)

(define-private (generate-token-id-list (max-id uint))
    (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10)
)

(define-private (check-token-ownership
        (token-id uint)
        (acc (list 10 uint))
    )
    (match (get-token token-id)
        token-data (if (is-eq (get owner token-data) tx-sender)
            (unwrap-panic (as-max-len? (append acc token-id) u10))
            acc
        )
        acc
    )
)

(define-public (get-items-by-owner (owner principal))
    (ok (filter-items-by-owner owner))
)

(define-private (filter-items-by-owner (owner principal))
    (let ((item-ids (generate-item-id-list (var-get next-item-id))))
        (fold check-item-ownership item-ids (list))
    )
)

(define-private (generate-item-id-list (max-id uint))
    (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10)
)

(define-private (check-item-ownership
        (item-id uint)
        (acc (list 10 uint))
    )
    (match (get-item item-id)
        item-data (if (is-eq (get owner item-data) tx-sender)
            (unwrap-panic (as-max-len? (append acc item-id) u10))
            acc
        )
        acc
    )
)

(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set contract-paused true)
        (ok true)
    )
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set contract-paused false)
        (ok true)
    )
)

(define-public (emergency-transfer
        (token-id uint)
        (new-owner principal)
    )
    (let ((token-data (unwrap! (get-token token-id) err-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)

        (map-set tokens { token-id: token-id }
            (merge token-data { owner: new-owner })
        )
        (ok true)
    )
)

(define-read-only (get-item-supply-info (item-id uint))
    (match (get-item item-id)
        item-data (ok {
            current-supply: (get token-supply item-data),
            max-supply: (get max-supply item-data),
            remaining: (- (get max-supply item-data) (get token-supply item-data)),
        })
        err-not-found
    )
)

(define-read-only (can-mint
        (item-id uint)
        (quantity uint)
    )
    (match (get-item item-id)
        item-data (let (
                (current-supply (get token-supply item-data))
                (max-supply (get max-supply item-data))
            )
            (ok (<= (+ current-supply quantity) max-supply))
        )
        err-not-found
    )
)

(define-public (transfer-item-ownership
        (item-id uint)
        (new-owner principal)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (item-owner (get owner item-data))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-eq tx-sender item-owner) err-unauthorized)

        (map-set items { item-id: item-id }
            (merge item-data { owner: new-owner })
        )
        (ok true)
    )
)

(define-public (stake-tokens
        (item-id uint)
        (quantity uint)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (user-tokens (get-user-tokens tx-sender item-id))
            (current-stake-id (var-get next-stake-id))
            (current-block burn-block-height)
            (user-stake-info (get-user-stake-info tx-sender item-id))
            (pool-info (get-staking-pool item-id))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (var-get staking-enabled) err-staking-not-active)
        (asserts! (> quantity u0) err-invalid-quantity)
        (asserts! (>= (get total-quantity user-tokens) quantity)
            err-insufficient-tokens
        )

        (map-set staking-positions { stake-id: current-stake-id } {
            user: tx-sender,
            item-id: item-id,
            quantity: quantity,
            staked-at: current-block,
            last-reward-claim: current-block,
            reward-rate: (var-get global-reward-rate),
            is-active: true,
        })

        (map-set user-stakes {
            user: tx-sender,
            item-id: item-id,
        } {
            total-staked: (+ (get total-staked user-stake-info) quantity),
            active-stakes: (+ (get active-stakes user-stake-info) u1),
            total-rewards: (get total-rewards user-stake-info),
        })

        (map-set user-item-tokens {
            user: tx-sender,
            item-id: item-id,
        } { total-quantity: (- (get total-quantity user-tokens) quantity) }
        )

        (update-staking-pool item-id (to-int quantity) 1)
        (var-set next-stake-id (+ current-stake-id u1))
        (ok current-stake-id)
    )
)

(define-public (unstake-tokens (stake-id uint))
    (let (
            (stake-position (unwrap! (get-staking-position stake-id) err-not-found))
            (staker (get user stake-position))
            (item-id (get item-id stake-position))
            (quantity (get quantity stake-position))
            (staked-at (get staked-at stake-position))
            (current-block burn-block-height)
            (staked-duration (- current-block staked-at))
            (pool-info (get-staking-pool item-id))
            (user-tokens (get-user-tokens staker item-id))
            (user-stake-info (get-user-stake-info staker item-id))
            (rewards (calculate-staking-rewards quantity staked-duration
                (get reward-rate stake-position)
                (get reward-multiplier pool-info)
            ))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-eq tx-sender staker) err-unauthorized)
        (asserts! (get is-active stake-position) err-nothing-staked)
        (asserts! (>= staked-duration (get min-stake-duration pool-info))
            err-staking-not-active
        )

        (map-set staking-positions { stake-id: stake-id }
            (merge stake-position { is-active: false })
        )

        (map-set user-stakes {
            user: staker,
            item-id: item-id,
        } {
            total-staked: (- (get total-staked user-stake-info) quantity),
            active-stakes: (- (get active-stakes user-stake-info) u1),
            total-rewards: (+ (get total-rewards user-stake-info) rewards),
        })

        (map-set user-item-tokens {
            user: staker,
            item-id: item-id,
        } { total-quantity: (+ (get total-quantity user-tokens) quantity) }
        )

        (update-staking-pool item-id (* -1 (to-int quantity)) -1)
        (ok {
            unstaked-quantity: quantity,
            rewards-earned: rewards,
        })
    )
)

(define-public (configure-staking-pool
        (item-id uint)
        (reward-multiplier uint)
        (min-stake-duration uint)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (item-owner (get owner item-data))
            (current-pool (get-staking-pool item-id))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-owner-or-operator item-owner tx-sender) err-unauthorized)
        (asserts! (> reward-multiplier u0) err-invalid-quantity)
        (asserts! (> min-stake-duration u0) err-invalid-quantity)

        (map-set item-staking-pools { item-id: item-id }
            (merge current-pool {
                reward-multiplier: reward-multiplier,
                min-stake-duration: min-stake-duration,
            })
        )
        (ok true)
    )
)

(define-public (claim-staking-rewards (stake-id uint))
    (let (
            (stake-position (unwrap! (get-staking-position stake-id) err-not-found))
            (staker (get user stake-position))
            (item-id (get item-id stake-position))
            (quantity (get quantity stake-position))
            (last-claim (get last-reward-claim stake-position))
            (current-block burn-block-height)
            (claim-duration (- current-block last-claim))
            (pool-info (get-staking-pool item-id))
            (user-stake-info (get-user-stake-info staker item-id))
            (rewards (calculate-staking-rewards quantity claim-duration
                (get reward-rate stake-position)
                (get reward-multiplier pool-info)
            ))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-eq tx-sender staker) err-unauthorized)
        (asserts! (get is-active stake-position) err-nothing-staked)
        (asserts! (> rewards u0) err-invalid-quantity)

        (map-set staking-positions { stake-id: stake-id }
            (merge stake-position { last-reward-claim: current-block })
        )

        (map-set user-stakes {
            user: staker,
            item-id: item-id,
        } {
            total-staked: (get total-staked user-stake-info),
            active-stakes: (get active-stakes user-stake-info),
            total-rewards: (+ (get total-rewards user-stake-info) rewards),
        })

        (ok rewards)
    )
)

(define-read-only (preview-staking-rewards (stake-id uint))
    (match (get-staking-position stake-id)
        stake-position (let (
                (quantity (get quantity stake-position))
                (last-claim (get last-reward-claim stake-position))
                (current-block burn-block-height)
                (claim-duration (- current-block last-claim))
                (item-id (get item-id stake-position))
                (pool-info (get-staking-pool item-id))
                (rewards (calculate-staking-rewards quantity claim-duration
                    (get reward-rate stake-position)
                    (get reward-multiplier pool-info)
                ))
            )
            (ok {
                stake-id: stake-id,
                pending-rewards: rewards,
                claim-duration: claim-duration,
                can-claim: (and (get is-active stake-position) (> rewards u0)),
            })
        )
        err-not-found
    )
)

(define-read-only (get-staking-info)
    {
        next-stake-id: (var-get next-stake-id),
        global-reward-rate: (var-get global-reward-rate),
        staking-enabled: (var-get staking-enabled),
    }
)

(define-public (update-global-reward-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-rate u0) err-invalid-quantity)
        (var-set global-reward-rate new-rate)
        (ok new-rate)
    )
)

(define-public (toggle-staking (enabled bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set staking-enabled enabled)
        (ok enabled)
    )
)

(define-read-only (get-token-history (token-id uint))
    (match (get-token token-id)
        token-data (ok {
            token-id: token-id,
            item-id: (get item-id token-data),
            current-owner: (get owner token-data),
            quantity: (get quantity token-data),
            acquired-at: (get acquired-at token-data),
            serial-number: (get serial-number token-data),
        })
        err-not-found
    )
)

(define-read-only (validate-transfer
        (token-id uint)
        (quantity uint)
        (caller principal)
    )
    (match (get-token token-id)
        token-data (let (
                (token-owner (get owner token-data))
                (token-quantity (get quantity token-data))
                (item-id (get item-id token-data))
                (item-data (unwrap! (get-item item-id) err-not-found))
            )
            (ok {
                is-owner: (is-eq caller token-owner),
                is-authorized: (is-authorized-operator token-owner caller),
                sufficient-quantity: (<= quantity token-quantity),
                is-transferable: (get transferable item-data),
                can-transfer: (and
                    (or (is-eq caller token-owner) (is-authorized-operator token-owner caller))
                    (<= quantity token-quantity)
                    (get transferable item-data)
                    (not (var-get contract-paused))
                ),
            })
        )
        err-not-found
    )
)

(define-public (purchase-tokens
        (item-id uint)
        (quantity uint)
        (recipient principal)
    )
    (let (
            (item-data (unwrap! (get-item item-id) err-not-found))
            (current-supply (get token-supply item-data))
            (max-supply (get max-supply item-data))
            (item-owner (get owner item-data))
            (price (get price-per-token item-data))
            (current-token-id (var-get next-token-id))
            (current-block u0)
            (recipient-tokens (get-user-tokens recipient item-id))
            (total-cost (* quantity price))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-quantity)
        (asserts! (> price u0) err-invalid-quantity)
        (asserts! (<= (+ current-supply quantity) max-supply)
            err-insufficient-tokens
        )

        (try! (stx-transfer? total-cost tx-sender item-owner))

        (map-set tokens { token-id: current-token-id } {
            item-id: item-id,
            owner: recipient,
            quantity: quantity,
            acquired-at: current-block,
            serial-number: (+ current-supply u1),
        })

        (map-set items { item-id: item-id }
            (merge item-data { token-supply: (+ current-supply quantity) })
        )

        (map-set user-item-tokens {
            user: recipient,
            item-id: item-id,
        } { total-quantity: (+ (get total-quantity recipient-tokens) quantity) }
        )

        (var-set next-token-id (+ current-token-id u1))
        (ok current-token-id)
    )
)

(define-read-only (quote-purchase-cost
        (item-id uint)
        (quantity uint)
    )
    (match (get-item item-id)
        item-data (let ((price (get price-per-token item-data)))
            (ok { total-cost: (* quantity price) })
        )
        err-not-found
    )
)

(define-private (accumulate-my-portfolio
        (item-id uint)
        (acc {
            total-items: uint,
            total-tokens: uint,
            total-staked: uint,
            active-stakes: uint,
            total-rewards: uint,
        })
    )
    (let (
            (maybe-user-tokens (map-get? user-item-tokens {
                user: tx-sender,
                item-id: item-id,
            }))
            (maybe-user-stake (map-get? user-stakes {
                user: tx-sender,
                item-id: item-id,
            }))
            (user-tokens (default-to { total-quantity: u0 } maybe-user-tokens))
            (user-stake-info (default-to {
                total-staked: u0,
                active-stakes: u0,
                total-rewards: u0,
            }
                maybe-user-stake
            ))
            (has-tokens (> (get total-quantity user-tokens) u0))
            (has-stake (> (get total-staked user-stake-info) u0))
            (owns-item (or has-tokens has-stake))
            (increment-items (if owns-item
                u1
                u0
            ))
        )
        {
            total-items: (+ (get total-items acc) increment-items),
            total-tokens: (+ (get total-tokens acc) (get total-quantity user-tokens)),
            total-staked: (+ (get total-staked acc) (get total-staked user-stake-info)),
            active-stakes: (+ (get active-stakes acc) (get active-stakes user-stake-info)),
            total-rewards: (+ (get total-rewards acc) (get total-rewards user-stake-info)),
        }
    )
)

(define-read-only (get-my-portfolio)
    (let (
            (item-ids (generate-item-id-list (var-get next-item-id)))
            (initial {
                total-items: u0,
                total-tokens: u0,
                total-staked: u0,
                active-stakes: u0,
                total-rewards: u0,
            })
        )
        (fold accumulate-my-portfolio item-ids initial)
    )
)
