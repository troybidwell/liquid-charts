# RR Keeper for Liquid Charts (formerly Sway Charts)

Keeps every trade's Take Profit locked to its Stop Loss at the ratio you choose.

- **Move the Stop Loss** and the Take Profit follows.
- **Move the Take Profit** and the Stop Loss follows.
- **Open a trade (or a limit/stop order) with a Stop Loss** and the Take Profit is set for you.

## The one line you change

Near the top of `RR_Keeper.js`:

```
var REWARD_RATIO = 2;      // 1 = 1:1    2 = 1:2    3 = 1:3    (1.5 = 1:1.5)
```

## How to run it

1. In Liquid Charts, open **Menu → Run script**.
2. Copy everything in `RR_Keeper.js` and paste it into the big white box.
3. Change the `REWARD_RATIO` number if you want a different ratio.
4. Click **SAVE** and give it a name such as `RR Keeper`. Saving lets you start it again later
   without pasting.
5. Run it. A pop-up should say **"RR Keeper ON. Ratio 1:2"**.

Look in the save options for a setting to **start the script automatically** when the
platform loads. If you turn it on, you won't have to start it each time.

## Important

- **It only works while Liquid Charts is open** (the browser tab or app). If you close it,
  your trades stay exactly as they are, but nothing adjusts them until you run the script again.
- **Confirmation pop-ups:** if the platform asks you to confirm every change the script
  makes, turn off trade confirmation for scripts in Liquid Charts' settings. A script isn't
  allowed to turn confirmation off by itself.
- **Breakeven:** once your Stop Loss is at your entry price or in profit, the script leaves that
  trade alone, so it never undoes a breakeven move.
- When a pending order fills at a slightly different price, the Take Profit is re-measured from
  the actual fill price.
- To change the ratio, stop the script, edit the number, save, and run it again.
- **Try it on a demo account first.**
