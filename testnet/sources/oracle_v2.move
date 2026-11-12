module spike_amm::amm_oracle_v2 {
  use std::error;
  use std::option::{Self, Option};
  use std::signer;

  use supra_framework::event;
  use supra_framework::fungible_asset::{Self, Metadata};
  use supra_framework::object::{Self, Object};
  use supra_framework::timestamp;

  use aptos_std::math64;
  use aptos_std::smart_table::{Self, SmartTable};
  use aptos_std::smart_vector::{Self, SmartVector};

  use spike_amm::amm_controller;
  use spike_amm::amm_factory;
  use spike_amm::oracle_library;
  use spike_amm::amm_pair::{Self, Pair};

  use razor_libs::sort;

  const MAX_U128: u128 = 340282366920938463463374607431768211455;

  const ERROR_ONLY_ADMIN: u64 = 1;
  const ERROR_INDEX_OUT_OF_BOUNDS: u64 = 2;
  const ERROR_TOKEN_NOT_FOUND: u64 = 7;
  const ERROR_ROUTER_LIST_FULL: u64 = 8;
  const ERROR_PRICE_CALCULATION_OVERFLOW: u64 = 9;
  const ERROR_DECIMAL_TOO_LARGE: u64 = 12;
  const ERROR_NOT_INITIALIZED: u64 = 13;
  const ERROR_ALREADY_INITIALIZED: u64 = 14;

  const CYCLE: u64 = 1800;
  const MIN_WINDOW: u64 = 900;
  const MAX_ROUTER_TOKENS: u64 = 20;

  struct Observation has copy, drop, store {
    timestamp: u64,
    price_0_cumulative: u128,
    price_1_cumulative: u128,
  }

  struct ObservationWindow has copy, drop, store {
    prev: Observation,
    curr: Observation,
  }

  struct OracleV2 has key {
    anchor_token: Option<Object<Metadata>>,
    windows: SmartTable<Object<Pair>, ObservationWindow>,
    router_tokens: SmartVector<Object<Metadata>>,
  }

  #[event]
  struct UpdateEvent has drop, store {
    pair: address,
    price_0_cumulative: u128,
    price_1_cumulative: u128,
    timestamp: u64,
  }

  #[event]
  struct RouterTokenEvent has drop, store {
    token: address,
    is_added: bool,
  }

  fun init_module(deployer: &signer) {
    move_to(deployer, OracleV2 {
      anchor_token: option::none(),
      windows: smart_table::new(),
      router_tokens: smart_vector::new(),
    });
  }

  public entry fun initialize_v2(admin: &signer, anchor_token: Object<Metadata>) acquires OracleV2 {
    assert!(signer::address_of(admin) == amm_controller::get_admin(), error::permission_denied(ERROR_ONLY_ADMIN));
    let oracle = borrow_global_mut<OracleV2>(@spike_amm);
    assert!(option::is_none(&oracle.anchor_token), error::invalid_state(ERROR_ALREADY_INITIALIZED));
    oracle.anchor_token = option::some(anchor_token);
  }

  #[view]
  public fun is_initialized(): bool acquires OracleV2 {
    if (!exists<OracleV2>(@spike_amm)) {
      return false
    };
    option::is_some(&borrow_global<OracleV2>(@spike_amm).anchor_token)
  }

  public fun update(tokenA: Object<Metadata>, tokenB: Object<Metadata>): bool acquires OracleV2 {
    if (tokenA == tokenB) {
      return false
    };
    if (!amm_factory::pair_exists(tokenA, tokenB)) {
      return false
    };
    let pair = amm_pair::liquidity_pool(tokenA, tokenB);
    if (amm_pair::is_locked(pair)) {
      return false
    };

    let now = timestamp::now_seconds();
    let (price_0, price_1, _) = oracle_library::current_cumulative_prices(pair);
    let fresh = Observation {
      timestamp: now,
      price_0_cumulative: price_0,
      price_1_cumulative: price_1,
    };

    let oracle = borrow_global_mut<OracleV2>(@spike_amm);
    if (!smart_table::contains(&oracle.windows, pair)) {
      smart_table::add(&mut oracle.windows, pair, ObservationWindow { prev: fresh, curr: fresh });
      emit_update(pair, fresh);
      return true
    };

    let window = smart_table::borrow_mut(&mut oracle.windows, pair);
    if (now <= window.curr.timestamp) {
      return false
    };
    if (now - window.curr.timestamp < CYCLE) {
      return false
    };

    window.prev = window.curr;
    window.curr = fresh;
    emit_update(pair, fresh);
    true
  }

  inline fun emit_update(pair: Object<Pair>, obs: Observation) {
    event::emit(UpdateEvent {
      pair: object::object_address(&pair),
      price_0_cumulative: obs.price_0_cumulative,
      price_1_cumulative: obs.price_1_cumulative,
      timestamp: obs.timestamp,
    });
  }

  inline fun wrap_delta(start: u128, end: u128): u128 {
    if (end < start) {
      MAX_U128 - start + end + 1
    } else {
      end - start
    }
  }

  #[view]
  public fun consult_v2(token_in: Object<Metadata>, token_out: Object<Metadata>): u128 acquires OracleV2 {
    if (token_in == token_out) {
      return 0
    };
    if (!amm_factory::pair_exists(token_in, token_out)) {
      return 0
    };
    let pair = amm_pair::liquidity_pool(token_in, token_out);
    if (amm_pair::is_locked(pair)) {
      return 0
    };

    let oracle = borrow_global<OracleV2>(@spike_amm);
    if (!smart_table::contains(&oracle.windows, pair)) {
      return 0
    };
    let window = smart_table::borrow(&oracle.windows, pair);

    let now = timestamp::now_seconds();
    if (now < window.curr.timestamp) {
      return 0
    };

    let use_prev = (now - window.curr.timestamp < MIN_WINDOW);
    if (use_prev && window.prev.timestamp >= window.curr.timestamp) {
      // The first window has no mature predecessor yet.
      return 0
    };

    let base = if (use_prev) { window.prev } else { window.curr };
    let time_elapsed = now - base.timestamp;
    if (time_elapsed == 0) {
      return 0
    };

    let (price_0, price_1, _) = oracle_library::current_cumulative_prices(pair);
    let (token0, _) = sort::sort_two_tokens(token_in, token_out);
    let price_delta = if (token0 == token_in) {
      wrap_delta(base.price_0_cumulative, price_0)
    } else {
      wrap_delta(base.price_1_cumulative, price_1)
    };

    price_delta / (time_elapsed as u128)
  }

  fun pair_reserve_of(pair: Object<Pair>, token: Object<Metadata>): u64 {
    let token0 = amm_pair::token0(pair);
    let (reserve0, reserve1) = amm_pair::get_oracle_reserves(pair);
    if (token == token0) {
      reserve0
    } else {
      reserve1
    }
  }

  fun route_liquidity_2hop(
    pair1: Object<Pair>,
    pair2: Object<Pair>,
    intermediate: Object<Metadata>,
    token_out: Object<Metadata>,
  ): u128 {
    let r_inter1 = pair_reserve_of(pair1, intermediate);
    let r_inter2 = pair_reserve_of(pair2, intermediate);
    let r_out2 = pair_reserve_of(pair2, token_out);
    if (r_inter2 == 0 || r_out2 == 0) {
      return 0
    };
    let bottleneck = if (r_inter1 < r_inter2) { r_inter1 } else { r_inter2 };
    let token_out_equiv = ((bottleneck as u256) * (r_out2 as u256)) / (r_inter2 as u256);
    (token_out_equiv as u128)
  }

  #[view]
  public fun consult_router_fallback(token_in: Object<Metadata>, token_out: Object<Metadata>): u128 acquires OracleV2 {
    if (token_in == token_out) {
      return 0
    };
    let best_price_q64: u128 = 0;
    let best_liquidity: u128 = 0;

    if (amm_factory::pair_exists(token_in, token_out)) {
      let pair = amm_pair::liquidity_pool(token_in, token_out);
      if (!amm_pair::is_locked(pair)) {
        let price_q64 = consult_v2(token_in, token_out);
        if (price_q64 > 0) {
          let liquidity = (pair_reserve_of(pair, token_out) as u128);
          if (liquidity > best_liquidity) {
            best_liquidity = liquidity;
            best_price_q64 = price_q64;
          };
        };
      };
    };

    let length = get_router_token_length();
    let i = 0;
    while (i < length) {
      let intermediate = get_router_token(i);
      if (intermediate != token_in && intermediate != token_out
          && amm_factory::pair_exists(token_in, intermediate)
          && amm_factory::pair_exists(intermediate, token_out)) {
        let pair1 = amm_pair::liquidity_pool(token_in, intermediate);
        let pair2 = amm_pair::liquidity_pool(intermediate, token_out);
        if (!amm_pair::is_locked(pair1) && !amm_pair::is_locked(pair2)) {
          let p1_q64 = consult_v2(token_in, intermediate);
          let p2_q64 = consult_v2(intermediate, token_out);
          if (p1_q64 > 0 && p2_q64 > 0) {
            let liquidity = route_liquidity_2hop(pair1, pair2, intermediate, token_out);
            if (liquidity > best_liquidity) {
              let price_u256 = (((p1_q64 as u256) * (p2_q64 as u256)) >> 64);
              if (price_u256 <= (MAX_U128 as u256)) {
                best_liquidity = liquidity;
                best_price_q64 = (price_u256 as u128);
              };
            };
          };
        };
      };
      i = i + 1;
    };

    best_price_q64
  }

  #[view]
  public fun get_average_price_v2(token: Object<Metadata>): u128 acquires OracleV2 {
    let anchor_token = get_anchor_token();

    if (token == anchor_token) {
      let anchor_decimals = fungible_asset::decimals(anchor_token);
      assert!(anchor_decimals <= 18, error::invalid_argument(ERROR_DECIMAL_TOO_LARGE));
      return (math64::pow(10, (anchor_decimals as u64)) as u128)
    };

    let raw_price_q64 = consult_router_fallback(token, anchor_token);
    if (raw_price_q64 == 0) {
      return 0
    };

    let token_decimals = fungible_asset::decimals(token);
    assert!(token_decimals <= 18, error::invalid_argument(ERROR_DECIMAL_TOO_LARGE));
    let decimal_factor = math64::pow(10, (token_decimals as u64));

    let price_u256 = ((raw_price_q64 as u256) * (decimal_factor as u256)) >> 64;
    assert!(price_u256 <= (MAX_U128 as u256), error::invalid_argument(ERROR_PRICE_CALCULATION_OVERFLOW));
    (price_u256 as u128)
  }

  #[view]
  public fun get_anchor_token(): Object<Metadata> acquires OracleV2 {
    let oracle = borrow_global<OracleV2>(@spike_amm);
    assert!(option::is_some(&oracle.anchor_token), error::invalid_state(ERROR_NOT_INITIALIZED));
    *option::borrow(&oracle.anchor_token)
  }

  public entry fun add_router_token(sender: &signer, token: Object<Metadata>) acquires OracleV2 {
    assert!(signer::address_of(sender) == amm_controller::get_admin(), error::permission_denied(ERROR_ONLY_ADMIN));
    let oracle = borrow_global_mut<OracleV2>(@spike_amm);
    let tokens = &mut oracle.router_tokens;

    assert!(smart_vector::length(tokens) < MAX_ROUTER_TOKENS, error::invalid_argument(ERROR_ROUTER_LIST_FULL));

    if (smart_vector::contains(tokens, &token)) {
      return
    };

    smart_vector::push_back(tokens, token);

    event::emit(RouterTokenEvent {
      token: object::object_address(&token),
      is_added: true,
    });
  }

  public entry fun remove_router_token(sender: &signer, token: Object<Metadata>) acquires OracleV2 {
    assert!(signer::address_of(sender) == amm_controller::get_admin(), error::permission_denied(ERROR_ONLY_ADMIN));
    let oracle = borrow_global_mut<OracleV2>(@spike_amm);
    let tokens = &mut oracle.router_tokens;
    let (found, index) = smart_vector::index_of(tokens, &token);
    assert!(found, error::invalid_argument(ERROR_TOKEN_NOT_FOUND));
    smart_vector::remove(tokens, index);

    event::emit(RouterTokenEvent {
      token: object::object_address(&token),
      is_added: false,
    });
  }

  #[view]
  public fun get_router_token_length(): u64 acquires OracleV2 {
    let oracle = borrow_global<OracleV2>(@spike_amm);
    smart_vector::length(&oracle.router_tokens)
  }

  #[view]
  public fun get_router_token(index: u64): Object<Metadata> acquires OracleV2 {
    let oracle = borrow_global<OracleV2>(@spike_amm);
    let tokens = &oracle.router_tokens;
    let length = smart_vector::length(tokens);
    assert!(index < length, error::invalid_argument(ERROR_INDEX_OUT_OF_BOUNDS));
    *smart_vector::borrow(tokens, index)
  }
}
