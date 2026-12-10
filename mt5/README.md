# RR Keeper: automatic Take Profit / Stop Loss ratio for MT5 (Liquid Brokers)

RR Keeper is a small MetaTrader 5 robot (an "Expert Advisor"). It keeps every trade's
Take Profit (TP) locked to its Stop Loss (SL) at a ratio you choose:

- **Move the SL** and the TP moves to keep the ratio.
- **Move the TP** and the SL moves to keep the ratio.
- **Open a new trade with an SL** and the TP is set for you.

## The one line you change

Near the top of `RR_Keeper.mq5`:

```
input double RewardRatio = 2.0;   // 1 = 1:1, 2 = 1:2, 3 = 1:3
```

| You want | Set it to |
|----------|-----------|
| 1:1      | `1.0`     |
| 1:2      | `2.0`     |
| 1:3      | `3.0`     |
| 1:1.5    | `1.5`     |

You can also change it without editing the file. Right-click the chart, choose
**Expert List**, select RR_Keeper, click **Properties**, open the **Inputs** tab, and change
**Reward ratio**.

## Example (1:2, buy trade)

Entry 2000.00, SL dragged to 1995.00. That's 5.00 of risk, so the TP goes to 2010.00
(10.00 of reward).
Drag the SL to 1997.00 (3.00 of risk) and the TP moves to 2006.00.

## Install (one time)

1. Log in to your Liquid Brokers account in **MetaTrader 5** (the desktop app).
2. In MT5 click **File → Open Data Folder**, then open `MQL5` → `Experts`.
3. Copy `RR_Keeper.mq5` into that `Experts` folder.
4. In MT5 press **F4** to open MetaEditor, open `RR_Keeper.mq5`, and press **F7** (Compile).
   The bottom panel should say `0 errors`.
5. Back in MT5, open the **Navigator** panel (Ctrl+N), find **Expert Advisors → RR_Keeper**,
   and drag it onto any chart.
6. In the window that pops up, tick **Allow Algo Trading**, set your ratio on the
   **Inputs** tab, and click OK.
7. Make sure the **Algo Trading** button in the top toolbar is green (switched on).

The chart's top-left corner shows `RR Keeper ON | Ratio 1:2`.
It manages **all** your trades on every symbol from that one chart.
MT5 must stay open for it to work.

## Good to know

- **Breakeven / trailing:** when your SL is at or past your entry (in profit), RR Keeper
  leaves that trade alone, so it never undoes a breakeven move.
- **Trades with no SL and no TP** are left alone.
- **Pending orders** (limit and stop orders) are managed too. Moving the entry line
  recalculates the TP.
- If a change is rejected (usually because the level is too close to the current price),
  the message is shown in the **Experts** tab at the bottom of MT5.
- It doesn't work inside the Liquid Charts platform. It only runs in MetaTrader 5.
- **Test it on a demo account first.**
