# 📦 Inventory Token System

A comprehensive smart contract system for managing digital inventory items and their associated tokens on the Stacks blockchain.

## 🚀 Features

- **📋 Item Management**: Create and manage inventory items with customizable properties
- **🪙 Token Minting**: Mint fungible tokens tied to specific inventory items
- **🔄 Token Transfers**: Transfer tokens between users with authorization controls
- **🔥 Token Burning**: Burn tokens to remove them from circulation
- **👥 Operator System**: Authorize operators to manage items and tokens on behalf of owners
- **⏸️ Emergency Controls**: Contract owner can pause/unpause operations
- **📊 Analytics**: Track supply, ownership, and token history

## 📋 Contract Overview

### Core Components

- **Items**: Inventory items with metadata, supply limits, and ownership
- **Tokens**: Individual token instances tied to items with quantities
- **Operators**: Authorized principals who can act on behalf of item owners
- **Metadata**: Additional item properties like category, rarity, and attributes

## 🛠️ Usage

### Creating an Item

```clarity
(contract-call? .inventory-token-system create-item
  "Sword of Power"           ;; name
  "A legendary weapon"       ;; description
  u1000                      ;; max-supply
  true                       ;; transferable
  u100                       ;; price-per-token
  "weapon"                   ;; category
  "legendary"                ;; rarity
  "attack:+50,durability:100" ;; attributes
)
```

### Minting Tokens

```clarity
(contract-call? .inventory-token-system mint-tokens
  u1                         ;; item-id
  u10                        ;; quantity
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 ;; recipient
)
```

### Transferring Tokens

```clarity
(contract-call? .inventory-token-system transfer-tokens
  u1                         ;; token-id
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 ;; new-owner
  u5                         ;; quantity
)
```

### Setting Operators

```clarity
(contract-call? .inventory-token-system set-operator
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 ;; operator
  true                       ;; authorized
)
```

## 📖 Read-Only Functions

### Get Item Information
```clarity
(contract-call? .inventory-token-system get-item u1)
```

### Get Token Information
```clarity
(contract-call? .inventory-token-system get-token u1)
```

### Get User Token Balance
```clarity
(contract-call? .inventory-token-system get-user-tokens 
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 u1)
```

### Check Supply Information
```clarity
(contract-call? .inventory-token-system get-item-supply-info u1)
```

### Validate Transfer
```clarity
(contract-call? .inventory-token-system validate-transfer u1 u5 tx-sender)
```

## 🔧 Administrative Functions

### Pause/Unpause Contract
```clarity
(contract-call? .inventory-token-system pause-contract)
(contract-call? .inventory-token-system unpause-contract)
```

### Emergency Transfer
```clarity
(contract-call? .inventory-token-system emergency-transfer
  u1                         ;; token-id
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 ;; new-owner
)
```

### Update Item Properties
```clarity
(contract-call? .inventory-token-system update-item-price u1 u150)
(contract-call? .inventory-token-system update-item-transferable u1 false)
```

## 🎯 Use Cases

- **🎮 Gaming**: In-game items, weapons, collectibles
- **🎨 NFT Marketplaces**: Digital art and collectibles with limited supplies
- **🏪 E-commerce**: Digital goods and licenses
- **🎫 Event Ticketing**: Limited edition tickets and passes
- **🏆 Loyalty Programs**: Reward points and achievement tokens

## ⚠️ Error Codes

- `u100`: Owner only operation
- `u101`: Item/Token not found
- `u102`: Already exists
- `u103`: Insufficient tokens
- `u104`: Unauthorized operation
- `u105`: Invalid quantity
- `u106`: Item not transferable

## 🧪 Testing

```bash
npm install
npm test
```

## 🚀 Deployment

1. Deploy using Clarinet
2. Initialize contract with your desired parameters
3. Create your first inventory items
4. Start minting and managing tokens!

## 📄 License

This project is open source and available under the MIT License.
