// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { ERC20 } from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import { MilestoneEscrow } from "../../src/MilestoneEscrow.sol";

/// @notice Returns false from transfers. `SafeERC20` must reject it.
contract FalseReturnERC20 {
    function balanceOf(address) external pure returns (uint256) {
        return 0;
    }

    function transfer(address, uint256) external pure returns (bool) {
        return false;
    }

    function transferFrom(address, address, uint256) external pure returns (bool) {
        return false;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }
}

/// @notice Takes a 10% fee on `transferFrom`. Deposits of this token must revert.
contract FeeOnTransferERC20 is ERC20 {
    constructor() ERC20("Fee", "FEE") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function transferFrom(address from, address to, uint256 value) public override returns (bool) {
        uint256 fee = value / 10;
        _spendAllowance(from, _msgSender(), value);
        _transfer(from, to, value - fee);
        if (fee != 0) _burn(from, fee);
        return true;
    }
}

/// @notice ERC-20 that returns no boolean. Acceptable to `SafeERC20`.
contract NoReturnERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
    }

    function transferFrom(address from, address to, uint256 amount) external {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
    }
}

/// @notice On transfer, attempts to re-enter the escrow and swallows the revert.
///         A successful outer call must still move funds exactly once.
contract ReenteringERC20 is ERC20 {
    enum Mode {
        NONE,
        APPROVE,
        FUND,
        WAIVE
    }

    MilestoneEscrow public target;
    uint256 public escrowId;
    uint256 public milestoneId;
    Mode public mode;
    bool public armed;
    uint256 public attempts;

    constructor() ERC20("Reentrant", "RENT") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function configure(MilestoneEscrow target_, uint256 escrowId_, uint256 milestoneId_, Mode mode_) external {
        target = target_;
        escrowId = escrowId_;
        milestoneId = milestoneId_;
        mode = mode_;
    }

    function arm() external {
        armed = true;
    }

    function transfer(address to, uint256 value) public override returns (bool) {
        bool ok = super.transfer(to, value);
        if (armed && mode != Mode.FUND) {
            armed = false;
            attempts += 1;
            if (mode == Mode.APPROVE) {
                try target.approveMilestone(escrowId, milestoneId) {} catch {}
            } else if (mode == Mode.WAIVE) {
                try target.waiveMilestone(escrowId, 2) {} catch {}
            }
        }
        return ok;
    }

    function transferFrom(address from, address to, uint256 value) public override returns (bool) {
        bool ok = super.transferFrom(from, to, value);
        if (armed && mode == Mode.FUND) {
            armed = false;
            attempts += 1;
            try target.fund(escrowId) {} catch {}
        }
        return ok;
    }
}
