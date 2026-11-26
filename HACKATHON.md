# Agent ID 黑客松报名资料

## 项目基本信息

**项目名称** BGOAT

**项目简介**

BGOAT 是 BNB Smart Chain 上的综合生态，涵盖代币发射台、Swap、Windows 做市工具与游戏大厅。发射台接入 Binance Agent ID，用户可以把项目链接交给 Agent，用自然语言准备认购、指定邀请人或申请符合条件的退款，并在钱包预览和确认交易。Swap 支持代币兑换与流动性管理，做市工具支持查池、多钱包管理和批量订单核对，游戏大厅提供云角牧场、斗地主、街机和钱包积分周榜。

**项目合约地址** [BGOAT Launch 公开发射工厂](https://bscscan.com/address/0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39#code)

**官网 / 产品入口** [BGOAT Launch](https://bgoat.xyz/launch) · [Agent Mint](https://bgoat.xyz/presale)

**X 链接** [@BGOATverse](https://x.com/BGOATverse)

## Agent ID 集成信息

**集成描述**

BGOAT 在发射台和平台币预售中接入 Binance Agent ID，用于识别 Agent 钱包和核验 Agent Mint 资格。官网支持按钱包地址查询 Agent ID，实际认购时智能合约核验付款钱包的资格并返回对应档位的精确报价。用户把项目链接交给 Agent 后，可用自然语言准备认购、指定邀请人或申请符合条件的退款，交易由用户在钱包中预览并确认。这样减少了手动找合约、计算付款和填写交易参数的步骤。

**主要应用场景** 身份识别 / 身份验证、权限管理 / 访问控制、交易 / DeFi 交互。

**产品已上线并可体验** Yes。体验地址为 [BGOAT 预售](https://bgoat.xyz/presale)。

## BNB Chain 合约信息

**第 9 题统计地址**

```text
0x2E77972B1C671a245b7C0a19ca09a6EA7B0D9981
0x5192721638E88a72329E31F186b3F97ff415f279
0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39
```

顺序为预售代理、BGOAT 代币、公开发射工厂。Binance Agent ID 是共用注册合约。

**第 10 题合约链接**

- [BGOAT 代币](https://bscscan.com/address/0x5192721638E88a72329E31F186b3F97ff415f279#code)
- [BGOAT Launch 公开发射工厂](https://bscscan.com/address/0xCCCCf4CD117C7c9955AA80cD8a10Da93075eFe39#code)

两份源码在 Sourcify 精确匹配。BscScan 的 Code 页验证状态提交前需单独确认。预售代理源码保留为非公开。

**主网上线记录** [BGOAT 预售开售回执](https://bscscan.com/tx/0xea40d0b86d9843938f118a90de44e6da1caf34ea511f1b310e2ebff49106e8dc)，区块 135826066。

**第 11 题 Agent ID 链上交互** Agent Mint 交易需要使用持有 Agent ID 的付款钱包。若活动只统计第 9 题填写的正式合约，本题以这些合约下实际成功的 Agent Mint 回执为准。

## 项目展示材料

**第 12 题产品演示视频** [BGOAT Agent ID 产品演示](https://bgoat.xyz/agentdemo/) · [MP4 直链](https://bgoat.xyz/agentdemo/bgoat.mp4)。60 秒，包含官网的 Agent ID 核验画面、主网只读交易准备结果和钱包预览流程。

**第 13 题代码仓库** [kaidilake01/bgoat-agent-id](https://github.com/kaidilake01/bgoat-agent-id)
