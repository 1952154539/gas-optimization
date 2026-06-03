# Gas Report V1 — 原始 NFTMarket 合约

## 合约: NFTMarket (src/NFTMarket.sol)

### 存储布局分析

```solidity
struct Listing {
    address seller;   // 20 bytes → slot 0, offset 0 (12 bytes 浪费)
    uint256 price;    // 32 bytes → slot 1, offset 0
    bool active;      // 1 byte  → slot 2, offset 0 (31 bytes 浪费)
}
// 每个 Listing 占用 3 个存储槽
```

### 部署成本

| 指标 | 数值 |
|------|------|
| Deployment Cost | 1,282,370 |
| Deployment Size | 6,013 bytes |

### 函数 Gas 消耗

| Function Name | Min | Avg | Median | Max | # Calls |
|---------------|-----|-----|--------|-----|---------|
| buyNFT | 28,911 | 69,417 | 69,417 | 109,924 | 2 |
| cancelListing | 28,975 | 59,829 | 59,829 | 90,684 | 2 |
| list | 22,750 | 126,990 | 160,710 | 160,710 | 8 |
| listings (view) | 7,592 | 7,592 | 7,592 | 7,592 | 2 |
| tokensReceived | 24,580 | 24,580 | 24,580 | 24,580 | 1 |

### 测试用例 Gas 消耗

| 测试用例 | Gas |
|----------|-----|
| test_List_Success | 233,887 |
| test_List_RevertIfNotOwner | 42,234 |
| test_List_RevertIfPriceZero | 89,332 |
| test_BuyNFT_Success | 410,413 |
| test_BuyNFT_RevertIfNotListed | 95,202 |
| test_TokensReceived_Success | 374,518 |
| test_TokensReceived_RevertIfNotPaymentToken | 38,540 |
| test_TokensReceived_RevertIfWrongPrice | 287,845 |
| test_CancelListing_Success | 302,548 |
| test_CancelListing_RevertIfNotSeller | 245,266 |

### 问题分析

1. **存储槽浪费**: `Listing` 结构体占用 3 个存储槽，其中 slot 0 浪费 12 bytes，slot 2 浪费 31 bytes
2. 每次 `list()` 写入 3 个 SSTORE（零值→非零值: 3 × 20,000 = 60,000 gas）
3. 每次 `delete` 清零 3 个 SSTORE（非零值→零值: 3 × 5,000 = 15,000 gas）
4. 每次读取 listing 需要 3 个 SLOAD
