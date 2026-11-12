module spike_amm::oracle_keepers {
    use std::error;

    use spike_amm::amm_oracle_v2;
    use supra_framework::object::{Self, Object};
    use supra_framework::fungible_asset::{Metadata};

    const ERROR_DEPRECATED_USE_V2: u64 = 11;

    public entry fun call_update_by_address(
        _sender: &signer,
        tokenA_address: address,
        tokenB_address: address
    ) {
        let tokenA: Object<Metadata> = object::address_to_object<Metadata>(tokenA_address);
        let tokenB: Object<Metadata> = object::address_to_object<Metadata>(tokenB_address);
        amm_oracle_v2::update(tokenA, tokenB);
    }

    public entry fun call_update_block_info(
        _sender: &signer
    ) {
        abort error::unavailable(ERROR_DEPRECATED_USE_V2)
    }
}
