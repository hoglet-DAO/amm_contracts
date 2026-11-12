module spike_amm::oracle_library {
  use supra_framework::object::Object;
  use supra_framework::timestamp;

  use spike_amm::amm_pair::{Self, Pair};
  
  use razor_libs::fixedpoint64;

  #[view]
  public fun current_block_timestamp(): u64 {
    timestamp::now_seconds()
  }

  inline fun add_cumulative_price_u128(acc: u128, price_q64: u128, time_elapsed: u128): u128 {
    let max_u128_mask: u256 = (razor_libs::math::max_u128() as u256);
    let total = (acc as u256) + ((price_q64 as u256) * (time_elapsed as u256));
    ((total & max_u128_mask) as u128)
  }

  #[view]
  public fun current_cumulative_prices(pair: Object<Pair>): (u128, u128, u64) {
    amm_pair::assert_unlocked(pair);
    let block_timestamp = current_block_timestamp();
    let (price0, price1) = amm_pair::get_cumulative_prices(pair);

    let (reserve0, reserve1) = amm_pair::get_oracle_reserves(pair);
    let block_timestamp_last = amm_pair::block_timestamp_last(pair);
    if (block_timestamp_last != block_timestamp && reserve0 != 0 && reserve1 != 0) {
      let time_elapsed = ((block_timestamp - block_timestamp_last) as u128);
      let p0_q64 = fixedpoint64::to_u128(fixedpoint64::fraction(reserve1, reserve0));
      let p1_q64 = fixedpoint64::to_u128(fixedpoint64::fraction(reserve0, reserve1));
      price0 = add_cumulative_price_u128(price0, p0_q64, time_elapsed);
      price1 = add_cumulative_price_u128(price1, p1_q64, time_elapsed);
    };

    (price0, price1, block_timestamp)
  }
}