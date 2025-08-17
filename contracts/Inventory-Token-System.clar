(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-tokens (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-quantity (err u105))
(define-constant err-item-not-transferable (err u106))

(define-data-var next-item-id uint u1)
(define-data-var next-token-id uint u1)
(define-data-var contract-paused bool false)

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
