// ====================================================================
//  RR KEEPER for Liquid Charts (formerly Sway Charts)
//  Paste this whole thing into:  Menu > Run script
//
//  Keeps every trade's Take Profit locked to its Stop Loss at your ratio.
//    - Move the Stop Loss   -> the Take Profit follows.
//    - Move the Take Profit -> the Stop Loss follows.
//    - Open a trade with a Stop Loss -> the Take Profit is set for you.
//
//  >>>>>>>>>>   THIS IS THE ONE LINE YOU CHANGE   <<<<<<<<<<
//
var REWARD_RATIO = 2;      // 1 = 1:1    2 = 1:2    3 = 1:3    (1.5 = 1:1.5)
//
// ====================================================================

// Optional settings. You can leave these alone.
var TP_CAN_MOVE_SL = true;          // true: dragging the TP moves the SL. false: TP snaps back.
var INCLUDE_PENDING_ORDERS = true;  // true: also manage limit/stop orders that haven't filled yet

// --------------------------------------------------------------------
// You don't need to change anything below this line.
// --------------------------------------------------------------------

var $known = {};      // orderId -> what the trade looked like last time we checked
var $busyUntil = {};  // orderId -> time until which we leave it alone (just changed it)
var $WAIT_MS = 1500;

function $market(instrumentId) {
    return Framework.Instruments.get(instrumentId);
}

function $roundPrice(instrumentId, price) {
    var m = $market(instrumentId);
    if (m && typeof m.RoundPrice === "function") return m.RoundPrice(price);
    var digits = (m && m.digits) ? m.digits : 5;
    return Number(price.toFixed(digits));
}

function $samePrice(instrumentId, a, b) {
    var m = $market(instrumentId);
    var tick = (m && m.tickSize) ? m.tickSize : 0.00001;
    return Math.abs(a - b) < tick / 2;
}

function $toast(text, isError) {
    // Normal messages vanish after 4 seconds, problems after 20. Click one to close it sooner.
    try {
        Framework.CreateToast({
            title: "RR Keeper",
            text: text,
            lifespan: isError ? 20 : 4,
            toastClass: isError ? "ToastError" : "ToastSuccess"
        });
    } catch (e) { }
}

function $errorText(r) {
    try {
        var t = Framework.Translation.TranslateError(r);
        if (t) return t;
    } catch (e) { }
    return "error code " + (r ? r.code : "unknown") + " (it may be too close to the current price)";
}

function $checkAll() {
    Framework.Orders.forEach(function (orderId) {
        try { $check(orderId); } catch (e) { console.error("RR Keeper", e); }
    });
}

function $fmt(instrumentId, price) {
    var m = $market(instrumentId);
    return price.toFixed((m && m.digits) ? m.digits : 5);
}

function $ratioText() {
    return "1:" + String(Math.round(REWARD_RATIO * 100) / 100);
}

function $check(orderId) {
    var o = Framework.Orders.get(orderId);
    if (!o) { delete $known[orderId]; return; }

    var type = o.orderType;
    var isTrade = FXB.OrderTypes.IsMarket(type);
    var isPending = FXB.OrderTypes.IsPending(type);
    if (!isTrade && !isPending) return;
    if (isPending && !INCLUDE_PENDING_ORDERS) return;

    // We just changed this one: give the platform a moment to catch up.
    if (Date.now() < ($busyUntil[orderId] || 0)) return;

    var sym = o.instrumentId;
    var isBuy = FXB.OrderTypes.IsLong(type);
    var entry = o.openPrice;
    var sl = o.sl || 0;
    var tp = o.tp || 0;

    var last = $known[orderId];
    // A pending order that just filled counts as a new trade (re-measured from the fill price).
    var isKnown = !!last && last.type === type;
    $known[orderId] = { type: type, entry: entry, sl: sl, tp: tp };

    // Stop already at breakeven or in profit: no risk left to measure, so leave it alone.
    if (sl > 0 && (isBuy ? sl >= entry : sl <= entry)) return;

    var slMoved = !isKnown || !$samePrice(sym, sl, last.sl) || !$samePrice(sym, entry, last.entry);
    var tpMoved = isKnown && !$samePrice(sym, tp, last.tp);

    var useSL = false, useTP = false;
    if (sl > 0 && slMoved) {
        useSL = true;                     // SL moved (or new trade): TP follows SL
    } else if (tp > 0 && (tpMoved || !isKnown)) {
        if (TP_CAN_MOVE_SL) useTP = true; // TP moved: SL follows TP
        else if (sl > 0) useSL = true;    // TP isn't allowed to lead: put TP back on the ratio
    }

    var newSL, newTP, risk;
    if (useSL) {
        risk = isBuy ? entry - sl : sl - entry;
        if (risk <= 0) return;
        newSL = sl;
        newTP = isBuy ? entry + risk * REWARD_RATIO : entry - risk * REWARD_RATIO;
    } else if (useTP) {
        var reward = isBuy ? tp - entry : entry - tp;
        if (reward <= 0) return;
        risk = reward / REWARD_RATIO;
        newTP = tp;
        newSL = isBuy ? entry - risk : entry + risk;
    } else {
        return;
    }

    if (newSL <= 0 || newTP <= 0) return;
    newSL = $roundPrice(sym, newSL);
    newTP = $roundPrice(sym, newTP);
    if ($samePrice(sym, newSL, sl) && $samePrice(sym, newTP, tp)) return;

    // Expect the new values, and pause on this order until the change has gone through.
    $known[orderId] = { type: type, entry: entry, sl: newSL, tp: newTP };
    $busyUntil[orderId] = Date.now() + 60000;

    Framework.SendOrder({
        orderId: orderId,
        tradingAction: FXB.OrderTypes.CHANGE,
        sl: newSL,
        tp: newTP
    }, function (Msg) {
        var r = Msg && Msg.result;
        var cancelled = r && r.code === FXB.ErrorCodes.CANCELLED;
        var failed = !r || r.isError || cancelled;
        if (failed) {
            // Keep your values, so we don't keep retrying the same change.
            $known[orderId] = { type: type, entry: entry, sl: sl, tp: tp };
            var why = cancelled ? "the change was cancelled at the confirmation pop-up"
                                : $errorText(r);
            $toast("Couldn't update " + sym + ": " + why
                   + "  [tried SL " + $fmt(sym, newSL) + ", TP " + $fmt(sym, newTP) + "]", true);
        } else {
            $toast(sym + ": " + (useTP ? "Stop Loss moved to " + $fmt(sym, newSL) : "Take Profit moved to " + $fmt(sym, newTP))
                   + "  (" + $ratioText() + ")");
        }
        $busyUntil[orderId] = Date.now() + $WAIT_MS;
        setTimeout(function () { $check(orderId); }, $WAIT_MS + 100);
    }, { showResultDialog: false });
}

// ---- Startup ----
if (!(REWARD_RATIO > 0)) {
    $toast("REWARD_RATIO must be bigger than 0 (e.g. 1, 2 or 3).");
    Framework.EndScript();
} else {
    Framework.OnMessage = function (Msg) {
        if (!Msg) return;
        if (Msg.is(FXB.MessageTypes.ORDER_CLOSE)) {
            (Msg.ordersClosed || []).forEach(function (o) {
                delete $known[o.orderId];
                delete $busyUntil[o.orderId];
            });
        }
        if (Msg.is(FXB.MessageTypes.ORDER_OPEN) || Msg.is(FXB.MessageTypes.ORDER_CHANGE)) {
            $checkAll();
        }
    };

    // Check everything that's already open, then keep checking once a second as a backup.
    $checkAll();
    setInterval($checkAll, 1000);

    $toast("ON. Ratio " + $ratioText() + ". Leave this running while you trade.");
    // The script keeps running until you stop it (it never calls EndScript).
}
