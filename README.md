# NFTMarket Gas 优化实践

> 基于 Solidity 存储布局（Storage Layout）知识，仅修改 struct 字段顺序，将 NFT 市场上架 Gas 降低 **13.6%**。

## 目录

- [项目背景](#项目背景)
- [NFTMarket 合约介绍](#nftmarket-合约介绍)
- [优化原理：存储布局与 Struct 打包](#优化原理存储布局与-struct-打包)
- [代码对比](#代码对比)
- [Gas 报告对比](#gas-报告对比)
- [深入分析：为什么这些操作省了 Gas](#深入分析为什么这些操作省了-gas)
- [项目结构](#项目结构)
- [运行测试](#运行测试)
- [关键经验总结](#关键经验总结)
- [参考资料](#参考资料)

---

## 项目背景

在以太坊上，每笔交易都需要支付 Gas 费用。对于 NFT 市场这类高频交互的合约，Gas 优化直接影响用户的使用成本和体验。本项目以 [nft-token](https://github.com/1952154539/nft-token) 仓库中的 `NFTMarket` 合约为基础，分析其存储布局并实施优化。

## NFTMarket 合约介绍

`NFTMarket` 是一个简单的 NFT 交易市场合约，核心功能：

| 函数 | 功能 | 涉及存储操作 |
|------|------|-------------|
| `list(nftContract, tokenId, price)` | 上架 NFT（NFT 转入市场托管） | **写入** Listing 到 storage |
| `buyNFT(nftContract, tokenId)` | 方式一：先 approve Token 再直接购买 | **读取 + 删除** Listing |
| `tokensReceived(from, amount, data)` | 方式二：通过 ERC20 回调购买 | **读取 + 删除** Listing |
| `cancelListing(nftContract, tokenId)` | 取消上架（NFT 归还卖家） | **读取 + 删除** Listing |
| `listings(nftContract, tokenId)` | 查询上架信息 | **读取** Listing |

合约的核心状态变量是一个嵌套 mapping：

```solidity
// nftContract => tokenId => Listing
mapping(address => mapping(uint256 => Listing)) public listings;
```

每次上架/购买/取消都会读写 `Listing` 结构体，因此 `Listing` 的存储效率是整个合约 Gas 表现的关键。

## 优化原理：存储布局与 Struct 打包

### Solidity 存储模型

以太坊存储是一个 key-value 数据库，每个 key（存储槽）对应一个 32 字节的 value。Solidity 编译器按照以下规则为 struct 字段分配存储槽：

1. 字段按**声明顺序**依次放入 32 字节的槽
2. 如果当前槽的**剩余空间**能容纳下一个字段，则**打包**在同一槽
3. 否则，新开一个槽

> 详细规则见：[Solidity 文档 - Layout in Storage](https://learnblockchain.cn/docs/solidity/internals/layout_in_storage.html)

### 优化前的存储布局（3 个槽）

```solidity
struct Listing {
    address seller;   // 20 bytes
    uint256 price;    // 32 bytes
    bool active;      // 1 byte
}
```

```
┌─────────────────────────────────────────────────────────┐
│ Slot 0: seller (20 bytes)          │   浪费 12 bytes    │
├─────────────────────────────────────────────────────────┤
│ Slot 1: price (32 bytes)                               │
├─────────────────────────────────────────────────────────┤
│ Slot 2: active (1 byte)            │   浪费 31 bytes    │
└─────────────────────────────────────────────────────────┘
总计：3 个存储槽，浪费 43 bytes
```

**为什么会浪费？** `address`（20 bytes）和 `uint256`（32 bytes）无法塞进同一个 32 字节槽（20 + 32 > 32），所以 `price` 被迫新开 slot 1。`bool` 只有 1 byte 但被 `price` 隔开，只能再开 slot 2。

### 优化后的存储布局（2 个槽）

```solidity
struct Listing {
    uint256 price;    // 32 bytes
    address seller;   // 20 bytes
    bool active;      // 1 byte
}
```

```
┌─────────────────────────────────────────────────────────┐
│ Slot 0: price (32 bytes)                               │
├─────────────────────────────────────────────────────────┤
│ Slot 1: seller (20 bytes)  │ active │  浪费 11 bytes   │
└─────────────────────────────────────────────────────────┘
总计：2 个存储槽，浪费 11 bytes（减少 1 个槽）
```

**为什么有效？** 将占满 32 字节的 `price` 放在前面，`address`（20 bytes）和 `bool`（1 byte）紧随其后，21 bytes < 32 bytes，完美打包在一个槽中。

## 代码对比

### V1 原始版本 — `src/NFTMarket.sol`

```solidity
struct Listing {
    address seller;     // slot 0
    uint256 price;      // slot 1
    bool active;        // slot 2
}

// list() 中写入 3 个存储槽
listings[nftContract][tokenId] = Listing({
    seller: msg.sender,
    price: price,
    active: true
});

// 每次 delete 清零 3 个存储槽
delete listings[nftContract][tokenId];
```

### V2 优化版本 — `src/NFTMarketOptimized.sol`

```solidity
struct Listing {
    uint256 price;      // slot 0
    address seller;     // slot 1 (offset 0)
    bool active;        // slot 1 (offset 20) — 与 seller 打包
}

// list() 中只写入 2 个存储槽
listings[nftContract][tokenId] = Listing({
    price: price,
    seller: msg.sender,
    active: true
});

// 每次 delete 只清零 2 个存储槽
delete listings[nftContract][tokenId];
```

**除了 struct 字段顺序和对应的构造语法调整，业务逻辑 100% 不变。**

## Gas 报告对比

### 环境

- Solidity 版本: 0.8.20+
- 测试框架: Foundry (forge)
- 优化器: 默认（未启用额外优化）

### 函数 Gas 消耗对比

| 函数 | V1 (原始) | V2 (优化) | 节省 Gas | 比例 |
|------|-----------|-----------|----------|------|
| **`list()`** 上架 | 160,710 | 138,912 | **-21,798** | **-13.6%** |
| `cancelListing()` 取消 | 90,684 | 89,458 | -1,226 | -1.4% |
| `buyNFT()` 购买 | 109,924 | 108,705 | -1,219 | -1.1% |
| `listings()` 查询 | 7,592 | 5,643 | -1,949 | **-25.7%** |
| `tokensReceived()` 回调购买 | 24,580 | 24,580 | — | — |

### 测试用例 Gas 消耗对比

| 测试用例 | V1 | V2 | 节省 |
|----------|-----|-----|------|
| `test_List_Success` | 233,887 | 210,140 | **-23,747 (-10.2%)** |
| `test_BuyNFT_Success` | 410,413 | 390,876 | -19,537 (-4.8%) |
| `test_CancelListing_Success` | 302,548 | 281,046 | -21,502 (-7.1%) |
| `test_TokensReceived_Success` | 374,518 | 349,900 | -24,618 (-6.6%) |
| `test_TokensReceived_RevertIfWrongPrice` | 287,845 | 264,097 | -23,748 (-8.2%) |

> 详细报告见 [gas_report_v1.md](./gas_report_v1.md) 和 [gas_report_v2.md](./gas_report_v2.md)

## 深入分析：为什么这些操作省了 Gas

### 1. `list()` — 首次上架写入

```
SSTORE 将存储槽从 0 写为非 0: 20,000 gas/槽
```

| 版本 | SSTORE 次数 | 存储 Gas |
|------|------------|----------|
| V1 | 3 次（seller、price、active 分别写入 3 个槽） | 3 × 20,000 = 60,000 |
| V2 | 2 次（price 写入 slot 0，seller+active 写入 slot 1） | 2 × 20,000 = 40,000 |
| **节省** | **少 1 次 SSTORE** | **-20,000** |

这是本次优化最大的收益来源。

### 2. `delete` — 取消 / 购买时清零

```
SSTORE 将存储槽从 非0 写为 0: 5,000 gas/槽（另含退款机制）
```

| 版本 | SSTORE 次数 | 存储 Gas |
|------|------------|----------|
| V1 | 3 次（清零 3 个槽） | 3 × 5,000 = 15,000 |
| V2 | 2 次（清零 2 个槽） | 2 × 5,000 = 10,000 |
| **节省** | **少 1 次 SSTORE** | **-5,000** |

### 3. `listings()` — 只读查询

```
SLOAD 从存储读一个槽: 2,100 gas/槽（warm）
```

| 版本 | SLOAD 次数 | 读取 Gas |
|------|-----------|----------|
| V1 | 3 次 | 3 × 2,100 ≈ 6,300 |
| V2 | 2 次 | 2 × 2,100 ≈ 4,200 |
| **节省** | **少 1 次 SLOAD** | **~2,100** |

### Gas 节省汇总

```
场景：用户上架一个 NFT 然后被购买（完整生命周期）

V1: list(160,710) + buyNFT(109,924) = 270,634 gas
V2: list(138,912) + buyNFT(108,705) = 247,617 gas

节省: 23,017 gas (约 8.5%)
以 30 gwei/gas、ETH $3000 计算，每次交易节省 ~$2.07
```

## 项目结构

```
gas-optimization/
├── src/
│   ├── NFTMarket.sol            # V1 原始合约
│   ├── NFTMarketOptimized.sol   # V2 优化合约
│   └── ...                      # 其他依赖合约（MyToken, MyNFT 等）
├── test/
│   ├── NFTMarket.t.sol          # V1 测试文件
│   └── NFTMarketOptimized.t.sol # V2 测试文件
├── gas_report_v1.md             # V1 详细 Gas 报告
├── gas_report_v2.md             # V2 详细 Gas 报告
└── README.md                    # 本文件
```

## 运行测试

```bash
# 克隆仓库
git clone git@github.com:1952154539/gas-optimization.git
cd gas-optimization

# 安装 Foundry 依赖
forge install

# 运行全部测试
forge test

# V1 Gas 报告
forge test --match-contract NFTMarketTest --gas-report

# V2 Gas 报告
forge test --match-contract NFTMarketOptimizedTest --gas-report
```

## 关键经验总结

1. **struct 字段顺序直接影响 Gas 成本**：大类型（`uint256`、`bytes32`）放前面占满整槽，小类型（`address`、`bool`、`uint96` 等）放后面让编译器自动打包

2. **每次 SSTORE 都很贵**：零值→非零值 20,000 gas，非零值→零值 5,000 gas。减少一个槽的读写就能省数千甚至上万 gas

3. **读写对称优化**：存储槽减少同时降低读（SLOAD）和写（SSTORE）的成本

4. **零风险优化**：只调整字段声明顺序，业务逻辑完全不变。所有 10 个测试用例在优化前后均通过

5. **读写分离思考**：纯查询函数（`listings()`）也能从存储槽压缩中受益，读取数据更少

## 参考资料

- [Solidity 文档：存储内存布局](https://learnblockchain.cn/docs/solidity/internals/layout_in_storage.html)
- [慢雾：智能合约 Gas 优化实践](https://learnblockchain.cn/openspace/1)
- [原始 NFTMarket 仓库](https://github.com/1952154539/nft-token)
- [Foundry Gas Tracking](https://book.getfoundry.sh/forge/gas-tracking)
