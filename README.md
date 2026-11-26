# BGOAT · Binance Agent ID

BGOAT 是 BNB Smart Chain 上的代币发射台、Swap、Windows 做市工具和游戏大厅。Agent ID 集成用于平台币预售和公开发射。用户把项目链接交给 Binance Agentic Wallet 后，可以用自然语言准备 Agent Mint、指定邀请人，或申请符合条件的退款。

- [BGOAT 官网](https://bgoat.xyz/) · [发射台](https://bgoat.xyz/launch) · [平台币预售](https://bgoat.xyz/presale)
- [Agent Mint 使用指南](https://bgoat.xyz/launch/docs/subscription/agentMint) · [Agent 操作规范](https://bgoat.xyz/launch/agent.txt) · [合约清单与接口](https://bgoat.xyz/launch/agent.json)
- [Swap](https://bgoat.xyz/swap) · [做市工具](https://bgoat.xyz/market) · [游戏大厅](https://bgoat.xyz/games) · [官方 X](https://x.com/BGOATverse)
- [参赛表单资料](HACKATHON.md)

## Agent ID 如何参与认购

1. Agent 根据项目链接定位认购合约。公开项目可通过发射工厂查询并核实。
2. 认购合约在 BSC 上检查实际付款钱包是否持有 Binance Agent ID。通过检查的钱包可以使用 Agent Mint 档位。认购合约提供份数限制、邀请人资格和精确付款金额的只读查询。
3. Agent 生成交易参数，在钱包内预览。用户确认签名后才提交交易。邀请人在符合条件的首笔认购时绑定，符合条件的 Agent Mint 订单可在预售售满前按订单退款。

### 体验

打开[平台币预售](https://bgoat.xyz/presale)，进入 Agent Mint 界面，输入 Agentic Wallet 的 BSC 地址即可查询 Agent ID。也可以把预售链接交给 Agent，再说「帮我准备铸造 1 份」。

## 主网部署

| BNB Smart Chain，chain ID 56 | 地址 |
| --- | --- |
| BGOAT 预售代理 | [0x2E77972B1C671a245b7C0a19ca09a6EA7B0D9981](https://bscscan.com/address/0x2E77972B1C671a245b7C0a19ca09a6EA7B0D9981) |
| BGOAT 代币 | [0x5192721638E88a72329E31F186b3F97ff415f279](https://bscscan.com/address/0x5192721638E88a72329E31F186b3F97ff415f279#code) |
| BGOAT Launch 公开发射工厂 | [0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39](https://bscscan.com/address/0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39#code) |
| Binance Agent ID 注册合约 | [0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F](https://bscscan.com/address/0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F) |

平台币预售使用 [`open()` 主网交易](https://bscscan.com/tx/0xea40d0b86d9843938f118a90de44e6da1caf34ea511f1b310e2ebff49106e8dc) 开放。BGOAT 代币和公开发射工厂均有 Sourcify Exact Match 源码核验记录。[代币](https://sourcify.dev/server/v2/contract/56/0x5192721638E88a72329E31F186b3F97ff415f279?fields=compilation) · [发射工厂](https://sourcify.dev/server/v2/contract/56/0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39?fields=compilation)

## 公开源码

公开发射工厂、公开发射认购模板、自动 LP 奖励、BGOAT 代币及其发行组件位于 [`contracts/src/subscription`](contracts/src/subscription)。编译输入中的 OpenZeppelin 依赖随仓库分发并保留原许可。预售代理的公开接口见[官网合约清单](https://bgoat.xyz/launch/agent.json)。

使用 Solidity 0.8.28，启用优化器（200 次）与 via IR，EVM 目标为 Paris。运行 `npm install` 和 `npm run compile` 可复核工厂与平台币的编译产物。

## English

BGOAT brings together a token launchpad, Swap, Windows market tools, and a games hub on BNB Smart Chain. Its launch contracts check Binance Agent ID for Agent Mint eligibility. Users can hand a project link to their Agent, request a mint or an eligible refund in plain language, and review the resulting transaction in their wallet.
