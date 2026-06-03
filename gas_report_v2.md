# Gas Report V2 — 优化后 NFTMarketOptimized 合约

## 合约: NFTMarketOptimized (src/NFTMarketOptimized.sol)

### 存储布局优化

```solidity
struct Listing {
    uint256 price;    // 32 bytes → slot 0, offset 0
    address seller;   // 20 bytes → slot 1, offset 0
    bool active;      // 1 byte  → slot 1, offset 20 (11 bytes 浪费)
}
// 每个 Listing 占用 2 个存储槽（从 3 个优化到 2 个）
// seller(20 bytes) 和 active(1 byte) 打包在同一个 slot 中
```

### 部署成本

| 指标 | 数值 | 变化 |
|------|------|------|
| Deployment Cost | 1,284,323 | +1,953 (+0.15%) |
| Deployment Size | 6,022 bytes | +9 bytes |

### 函数 Gas 消耗

| Function Name | Min | Avg | Median | Max | # Calls |
|---------------|-----|-----|--------|-----|---------|
| buyNFT | 26,962 | 67,833 | 67,833 | 108,705 | 2 |
| cancelListing | 27,027 | 58,242 | 58,242 | 89,458 | 2 |
| list | 22,750 | 110,641 | 138,912 | 138,912 | 8 |
| listings (view) | 5,643 | 5,643 | 5,643 | 5,643 | 2 |
| tokensReceived | 24,580 | 24,580 | 24,580 | 24,580 | 1 |

### 测试用例 Gas 消耗

| 测试用例 | Gas | 节省 |
|----------|-----|------|
| test_List_Success | 210,140 | -23,747 (-10.2%) |
| test_List_RevertIfNotOwner | 42,234 | 0 (未命中存储写入) |
| test_List_RevertIfPriceZero | 89,332 | 0 (未命中存储写入) |
| test_BuyNFT_Success | 390,876 | -19,537 (-4.8%) |
| test_BuyNFT_RevertIfNotListed | 93,253 | -1,949 |
| test_TokensReceived_Success | 349,900 | -24,618 (-6.6%) |
| test_TokensReceived_RevertIfNotPaymentToken | 38,540 | 0 (提前 revert) |
| test_TokensReceived_RevertIfWrongPrice | 264,097 | -23,748 |
| test_CancelListing_Success | 281,046 | -21,502 (-7.1%) |
| test_CancelListing_RevertIfNotSeller | 221,520 | -23,746 |

### 优化效果总结

| 场景 | V1 Gas | V2 Gas | 节省 | 百分比 |
|------|--------|--------|------|--------|
| list (上架) | 160,710 | 138,912 | 21,798 | -13.6% |
| buyNFT (购买) | 109,924 | 108,705 | 1,219 | -1.1% |
| cancelListing (取消) | 90,684 | 89,458 | 1,226 | -1.4% |
| listings (查询) | 7,592 | 5,643 | 1,949 | -25.7% |

### 优化原理

根据 Solidity 存储布局规则，struct 字段按声明顺序存储:
- **优化前**: `address`(20) → `uint256`(32) → `bool`(1) = 3 个槽
  - seller 占 slot 0, 剩余 12 bytes 放不下 uint256 price
  - price 独占 slot 1
  - active 占 slot 2
- **优化后**: `uint256`(32) → `address`(20) → `bool`(1) = 2 个槽
  - price 占 slot 0
  - seller(20) + active(1) 共 21 bytes, 打包在 slot 1
- 节省 1 个 SSTORE (首次写入 ~20,000 gas, 清零 ~5,000 gas)
- 节省 1 个 SLOAD (读取 ~2,100 gas warm)
