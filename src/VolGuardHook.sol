// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";

/**
 * @title VolGuardHook
 * @notice A Uniswap V4 hook that turns a pool into a *volatility- and size-aware*
 *         dynamic-fee market.
 *
 *         For every swap, the fee is recomputed in `beforeSwap`:
 *
 *           fee = BASE_FEE
 *               + volatilitySurcharge   (how far price moved since the last swap)
 *               + sizeSurcharge         (how large this swap is)
 *
 *         and capped at MAX_FEE.
 *
 *         Why this matters:
 *           - Calm markets / small trades pay a low fee  -> the pool stays
 *             competitive and attracts volume.
 *           - Volatile markets / whale trades pay a high fee -> LPs are
 *             compensated for adverse selection and sandwich/MEV attacks become
 *             far less profitable.
 *
 *         The pool MUST be created as a dynamic-fee pool (its `key.fee` must be
 *         `LPFeeLibrary.DYNAMIC_FEE_FLAG`). For any non-dynamic pool the hook
 *         simply returns no override and behaves as a no-op.
 */
contract VolGuardHook is BaseHook {
    using PoolIdLibrary for PoolKey;
    using LPFeeLibrary for uint24;
    using StateLibrary for IPoolManager;

    // -------------------------------------------------------------------------
    // Fee parameters (in pips: hundredths of a basis point; 10_000 pips = 1%)
    // -------------------------------------------------------------------------

    /// @notice Floor fee applied to every swap (500 = 0.05%).
    uint24 public constant BASE_FEE = 500;

    /// @notice Hard cap so a single swap can never be charged an absurd fee (50_000 = 5%).
    uint24 public constant MAX_FEE = 50_000;

    /// @notice Pips of fee added per 1 bip of price deviation since the last swap.
    ///         A 1% (=100 bip) price move adds 100 * 200 = 20_000 pips = 2%.
    uint256 public constant VOL_FEE_PER_BIP = 200;

    /// @notice Swap input size (in token wei) that incurs the full size surcharge.
    uint256 public constant LARGE_SWAP_THRESHOLD = 50 ether;

    /// @notice Max fee contributed by swap size, reached at LARGE_SWAP_THRESHOLD (20_000 = 2%).
    uint24 public constant MAX_SIZE_FEE = 20_000;

    // -------------------------------------------------------------------------
    // State
    // -------------------------------------------------------------------------

    /// @notice sqrtPriceX96 recorded at the start of the previous swap, per pool.
    ///         Used as the reference point to measure realized volatility.
    mapping(PoolId => uint160) public lastSqrtPriceX96;

    /// @notice Emitted on every swap so dashboards / demos can visualize the live fee.
    event FeeAdjusted(
        PoolId indexed poolId,
        uint24 totalFee,
        uint24 volatilityFee,
        uint24 sizeFee,
        uint256 deviationBips,
        uint256 swapAmount
    );

    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: false,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    // -------------------------------------------------------------------------
    // Hook logic
    // -------------------------------------------------------------------------

    function _beforeSwap(address, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        internal
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        // Only dynamic-fee pools may receive a fee override; otherwise no-op.
        if (!key.fee.isDynamicFee()) {
            return (BaseHook.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
        }

        PoolId poolId = key.toId();
        (uint160 currentSqrtPrice,,,) = poolManager.getSlot0(poolId);

        // ---- 1. Volatility component -----------------------------------------
        uint256 deviationBips = _deviationBips(lastSqrtPriceX96[poolId], currentSqrtPrice);
        uint256 volFee = deviationBips * VOL_FEE_PER_BIP;
        if (volFee > MAX_FEE) volFee = MAX_FEE;

        // Record this swap's starting price as the reference for the next swap.
        lastSqrtPriceX96[poolId] = currentSqrtPrice;

        // ---- 2. Size component ----------------------------------------------
        uint256 swapAmount = _abs(params.amountSpecified);
        uint256 sizeFee;
        if (swapAmount >= LARGE_SWAP_THRESHOLD) {
            sizeFee = MAX_SIZE_FEE;
        } else {
            sizeFee = (swapAmount * MAX_SIZE_FEE) / LARGE_SWAP_THRESHOLD;
        }

        // ---- 3. Combine & cap ------------------------------------------------
        uint256 totalFee = uint256(BASE_FEE) + volFee + sizeFee;
        if (totalFee > MAX_FEE) totalFee = MAX_FEE;

        emit FeeAdjusted(poolId, uint24(totalFee), uint24(volFee), uint24(sizeFee), deviationBips, swapAmount);

        // Set the OVERRIDE flag so the PoolManager uses this fee for this swap only.
        uint24 feeWithFlag = uint24(totalFee) | LPFeeLibrary.OVERRIDE_FEE_FLAG;
        return (BaseHook.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, feeWithFlag);
    }

    // -------------------------------------------------------------------------
    // View helpers (handy for tests, dashboards and the demo)
    // -------------------------------------------------------------------------

    /// @notice Preview the fee that would apply to a swap of `swapAmount` given the
    ///         pool's current price, without sending a transaction.
    function quoteFee(PoolKey calldata key, uint256 swapAmount) external view returns (uint24 totalFee) {
        (uint160 currentSqrtPrice,,,) = poolManager.getSlot0(key.toId());
        uint256 deviationBips = _deviationBips(lastSqrtPriceX96[key.toId()], currentSqrtPrice);

        uint256 volFee = deviationBips * VOL_FEE_PER_BIP;
        if (volFee > MAX_FEE) volFee = MAX_FEE;

        uint256 sizeFee = swapAmount >= LARGE_SWAP_THRESHOLD
            ? MAX_SIZE_FEE
            : (swapAmount * MAX_SIZE_FEE) / LARGE_SWAP_THRESHOLD;

        uint256 fee = uint256(BASE_FEE) + volFee + sizeFee;
        if (fee > MAX_FEE) fee = MAX_FEE;
        totalFee = uint24(fee);
    }

    /// @dev Relative deviation between two sqrt prices, in basis points (1 bip = 0.01%).
    ///      Returns 0 on the very first swap (no reference price yet).
    function _deviationBips(uint160 previous, uint160 current) internal pure returns (uint256) {
        if (previous == 0) return 0;
        uint256 diff = current > previous ? uint256(current - previous) : uint256(previous - current);
        return (diff * 10_000) / uint256(previous);
    }

    /// @dev Absolute value of an int256 as uint256.
    function _abs(int256 x) internal pure returns (uint256) {
        return x < 0 ? uint256(-x) : uint256(x);
    }
}
