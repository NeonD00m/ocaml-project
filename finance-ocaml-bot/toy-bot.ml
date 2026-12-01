(* =========================================================================
   1. DOMAIN TYPES (Making illegal states unrepresentable)
   ========================================================================= *)

type ticker = Ticker of string
type price  = Price of float
type qty    = Qty of int

type side = Buy | Sell

type order = {
  ticker : ticker;
  side   : side;
  price  : price;
  qty    : qty;
}

(* Incoming market tick from an exchange feed *)
type market_tick = {
  ticker    : ticker;
  best_bid  : price;  (* Highest price someone will buy at *)
  best_ask  : price;  (* Lowest price someone will sell at *)
  fair_val  : price;  (* Our internal quant model's estimated true value *)
}

(* Immutable state of our trading desk *)
type bot_state = {
  cash        : float;
  position    : int;    (* Positive = long shares, Negative = short shares *)
  max_pos     : int;    (* Risk limit: never hold more than this many shares *)
  trade_count : int;
}

(* =========================================================================
   2. STRATEGY ENGINE (Pure function: State + Tick -> Action)
   ========================================================================= *)

(* Given current risk state and a market tick, decide whether to trade *)
let decide_trade (state : bot_state) (tick : market_tick) : order option =
  let Price bid  = tick.best_bid in
  let Price ask  = tick.best_ask in
  let Price fair = tick.fair_val in
  let edge_threshold = 0.05 in (* Minimum profit edge required to trade *)

  (* Rule 1: If ask is significantly below our fair value, BUY *)
  if fair -. ask > edge_threshold && state.position < state.max_pos then
    Some {
      ticker = tick.ticker;
      side   = Buy;
      price  = tick.best_ask;
      qty    = Qty 10;
    }

  (* Rule 2: If bid is significantly above our fair value, SELL *)
  else if bid -. fair > edge_threshold && state.position > -state.max_pos then
    Some {
      ticker = tick.ticker;
      side   = Sell;
      price  = tick.best_bid;
      qty    = Qty 10;
    }

  (* Rule 3: No edge or risk limit hit -> Do nothing *)
  else
    None

(* =========================================================================
   3. EXECUTION & RISK ENGINE (Pure state transition)
   ========================================================================= *)

(* Applies an executed order to our state, returning a brand-new state *)
let apply_fill (state : bot_state) (ord : order) : bot_state =
  let Price p = ord.price in
  let Qty q   = ord.qty in
  let notional = p *. float_of_int q in
  match ord.side with
  | Buy ->
      { state with
        cash        = state.cash -. notional;
        position    = state.position + q;
        trade_count = state.trade_count + 1;
      }
  | Sell ->
      { state with
        cash        = state.cash +. notional;
        position    = state.position - q;
        trade_count = state.trade_count + 1;
      }

(* =========================================================================
   4. SIMULATION LOOP & CLI INTERFACE
   ========================================================================= *)

let print_tick_report (tick : market_tick) (action : order option) (state : bot_state) =
  let Ticker sym = tick.ticker in
  let Price bid  = tick.best_bid in
  let Price ask  = tick.best_ask in
  let Price fair = tick.fair_val in

  let action_str =
    match action with
    | None -> "HOLD (No edge / Risk limit)"
    | Some { side = Buy; price = Price p; qty = Qty q; _ } ->
        Printf.sprintf "BUY  %d @ $%.2f" q p
    | Some { side = Sell; price = Price p; qty = Qty q; _ } ->
        Printf.sprintf "SELL %d @ $%.2f" q p
  in
  Printf.printf "[%s] Bid: $%.2f | Ask: $%.2f | Fair: $%.2f  -->  %-26s | Pos: %3d | Cash: $%8.2f\n"
    sym bid ask fair action_str state.position state.cash

(* Recursively process a stream of market ticks using List.fold_left *)
let run_simulation (initial_state : bot_state) (feed : market_tick list) : bot_state =
  List.fold_left
    (fun current_state tick ->
      let decision = decide_trade current_state tick in
      let next_state =
        match decision with
        | None -> current_state
        | Some ord -> apply_fill current_state ord
      in
      print_tick_report tick decision next_state;
      next_state)
    initial_state
    feed

(* =========================================================================
   5. ENTRY POINT (Simulated Market Feed)
   ========================================================================= *)

let () =
  let starting_desk = {
    cash        = 10000.00;
    position    = 0;
    max_pos     = 20; (* Hard cap of +/- 20 shares *)
    trade_count = 0;
  } in

  let aapl = Ticker "AAPL" in
  let market_feed = [
    { ticker = aapl; best_bid = Price 150.00; best_ask = Price 150.10; fair_val = Price 150.05 }; (* Tight spread: HOLD *)
    { ticker = aapl; best_bid = Price 149.80; best_ask = Price 149.90; fair_val = Price 150.05 }; (* Underpriced: BUY 10 *)
    { ticker = aapl; best_bid = Price 149.70; best_ask = Price 149.85; fair_val = Price 150.05 }; (* Still cheap: BUY 10 *)
    { ticker = aapl; best_bid = Price 149.60; best_ask = Price 149.70; fair_val = Price 150.05 }; (* Cheap, but at max_pos (20): HOLD! *)
    { ticker = aapl; best_bid = Price 150.30; best_ask = Price 150.45; fair_val = Price 150.05 }; (* Overpriced: SELL 10 *)
  ] in

  print_endline "--- STARTING QUANT BOT SIMULATION ---";
  let final_state = run_simulation starting_desk market_feed in
  Printf.printf "--- DONE: Executed %d trades | Final Position: %d | Final Cash: $%.2f ---\n"
    final_state.trade_count final_state.position final_state.cash
