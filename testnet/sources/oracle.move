module spike_amm::amm_oracle {
  use std::signer;
  use std::error;
  
  use supra_framework::block;
  use supra_framework::event;
  use supra_framework::fungible_asset::Metadata;
  use supra_framework::object::Object;
  use supra_framework::timestamp;

  use aptos_std::simple_map::{Self, SimpleMap};
  use aptos_std::smart_vector::{Self, SmartVector};

  use spike_amm::amm_controller;
  use spike_amm::amm_pair::Pair;

  const ERROR_ONLY_ADMIN: u64 = 1;
  const ERROR_DEPRECATED_USE_V2: u64 = 11;

  struct Observation has copy, drop, store {
    timestamp: u64,
    price_0_cumulative: u128,
    price_1_cumulative: u128,
  }

  struct BlockInfo has copy, drop, store {
    height: u64,
    timestamp: u64,
  }

  struct Oracle has key {
    anchor_token: Object<Metadata>,
    block_info: BlockInfo,
    pair_observations: SimpleMap<Object<Pair>, Observation>,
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

  public entry fun initialize(sender: &signer, anchor_token: Object<Metadata>) {
    assert!(signer::address_of(sender) == amm_controller::get_admin(), error::permission_denied(ERROR_ONLY_ADMIN));
    if (is_initialized()) {
        return
    };
    let swap_signer = &amm_controller::get_signer();
    move_to(swap_signer, Oracle {
        anchor_token: anchor_token,
        block_info: BlockInfo {
            height: block::get_current_block_height(),
            timestamp: timestamp::now_seconds(),
        },
        pair_observations: simple_map::new<Object<Pair>, Observation>(),
        router_tokens: smart_vector::new<Object<Metadata>>(),
    });
  }

  #[view]
  public fun is_initialized(): bool {
    let signer_address = amm_controller::get_signer_address();
    exists<Oracle>(signer_address)
  }

  public fun update(_tokenA: Object<Metadata>, _tokenB: Object<Metadata>): bool {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  public fun update_block_info(): bool {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun consult_v2(
    _token_in: Object<Metadata>,
    _token_out: Object<Metadata>,
): u128 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }


  // @deprecated DEPRECATED. This function may produce inaccurate results or fail due to overflow.
  // It returns a `u64`, which may be insufficient for representing the value of tokens with high prices or large amounts.
  //
  // Please use the safer `get_quantity_v2`, which leverages a `u128` return type for greater precision and safety.

  #[view]
  public fun get_quantity(_token: Object<Metadata>, _amount: u64): u64 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun consult_router_fallback(_token_in: Object<Metadata>, _token_out: Object<Metadata>): u128 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_quantity_v2(_token: Object<Metadata>, _amount: u64): u128 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  // @deprecated LEGACY VIEW FUNCTION. Prone to overflow errors during intermediate calculations.
  // This function relies on other deprecated `v1` methods, making it unsafe for pairs with significant liquidity or price.
  // While it returns a `u128`, its internal logic can still fail.
  //
  // For reliable and safe price discovery, please use the fully upgraded `get_average_price_v2`.

  #[view]
  public fun get_average_price(_token: Object<Metadata>): u128 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_average_price_v2(_token: Object<Metadata>): u128 {
      abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_current_price(_token: Object<Metadata>): u128 {
      abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }
  
  // @deprecated DEPRECATED. Susceptible to overflow and loss of precision.
  // The total value of the liquidity pool may exceed the `u64` limit, leading to incorrect valuations or transaction failures.
  //
  // For accurate and safe LP token valuation, please use `get_lp_token_value_v2`, which returns a `u128`.

  #[view]
  public fun get_lp_token_value(_lp_token: Object<Pair>, _amount: u64): u64 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_lp_token_value_v2(_lp_token: Object<Pair>, _amount: u64): u128 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_anchor_token(): Object<Metadata> acquires Oracle {
    let signer_address = amm_controller::get_signer_address();
    borrow_global<Oracle>(signer_address).anchor_token
  }

  #[view]
  public fun get_average_block_time(): u64 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  public entry fun add_router_token(_sender: &signer, _token: Object<Metadata>) {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  public entry fun remove_router_token(_sender: &signer, _token: Object<Metadata>) {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_router_token_length(): u64 {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun is_router_token(_token: Object<Metadata>): bool {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_router_token(_index: u64): Object<Metadata> {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }

  #[view]
  public fun get_router_token_address(_index: u64): address {
    abort error::unavailable(ERROR_DEPRECATED_USE_V2)
  }
}