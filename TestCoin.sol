// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20BurnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20PermitUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";


contract TestCoin is 
    Initializable,
    ERC20Upgradeable,
    ERC20BurnableUpgradeable,
    ERC20PausableUpgradeable,
    ERC20PermitUpgradeable,
    OwnableUpgradeable,
    UUPSUpgradeable,
    ReentrancyGuardUpgradeable
{
    using SafeERC20 for IERC20;
    address public upgradeController;
    
    uint256 public constant INITIAL_SUPPLY = 3000000000 * 10**18;
    uint256 public constant MAX_SUPPLY = 20000000000 * 10**18;
    
    bool public antiBotEnabled;
    bool public tradingEnabled;
    uint256 public maxTransactionAmount;
    uint256 public maxWalletAmount;
    uint256 public cooldownPeriod;
    uint256 public maxTransactionsPerPeriod;
    uint256 public transactionPeriod;
    // New state variable for flash loan protection
    uint256 public largeTransferThreshold;
    uint256 public minHoldingPeriod;
    
    mapping(address => bool) public blacklisted;
    mapping(address => bool) public whitelisted;
    mapping(address => uint256) public lastTransactionTime;
    mapping(address => uint256) public transactionCount;
    // New mapping to track last large receipt time
    mapping(address => uint256) public lastLargeReceiptTime;
    
    event Blacklisted(address indexed account, bool status);
    event Whitelisted(address indexed account, bool status);
    event AntiBotToggled(bool enabled);
    event TradingToggled(bool enabled);
    event MaxTransactionAmountUpdated(uint256 newAmount);
    event MaxWalletAmountUpdated(uint256 newAmount);
    event CooldownPeriodUpdated(uint256 newPeriod);
    event UpgradeControllerUpdated(address newController);
    // New event for flash loan protection
    event LargeTransferProtectionUpdated(uint256 threshold, uint256 holdingPeriod);
    
    error BlacklistedAddress();
    error MaxTransactionExceeded();
    error CooldownNotExpired();
    error TooManyTransactions();
    error MaxWalletExceeded();
    error TradingNotEnabled();
    error HoldingPeriodNotElapsed();
    
    function initialize(address _owner, address _recipient) public initializer {
        __ERC20_init("Test coin", "Test");
        __ERC20Burnable_init();
        __ERC20Pausable_init();
        __ERC20Permit_init("Test coin");
        __Ownable_init(_owner);
        __UUPSUpgradeable_init();
        __ReentrancyGuard_init();
        
        antiBotEnabled = true;
        tradingEnabled = true;
        maxTransactionAmount = 1000000 * 10**18; // Adjusted to 1 million tokens
        maxWalletAmount = 100000000 * 10**18; // 100 million tokens
        cooldownPeriod = 30; // 30 seconds
        maxTransactionsPerPeriod = 3;
        transactionPeriod = 300; // 5 minutes
        upgradeController = _owner;
        // Initialize flash loan protection
        largeTransferThreshold = 1000000 * 10**18; // 1 million tokens
        minHoldingPeriod = 1 hours; // 1 hour holding period
        
        _mint(_recipient, INITIAL_SUPPLY);
    }
    
    function _update(address from, address to, uint256 value) internal override(ERC20Upgradeable, ERC20PausableUpgradeable) {
        _checkAntiBotMeasures(from, to, value);
        super._update(from, to, value);
    }
    
    function _checkAntiBotMeasures(address from, address to, uint256 amount) internal {
        if (from == address(0) || to == address(0)) {
            // Update last large receipt time for minting
            if (to != address(0) && amount >= largeTransferThreshold) {
                lastLargeReceiptTime[to] = block.timestamp;
            }
            return;
        }
        
        if (!tradingEnabled) revert TradingNotEnabled();
        if (blacklisted[from] || blacklisted[to]) revert BlacklistedAddress();
        if (whitelisted[from] || whitelisted[to]) return;
        
        if (antiBotEnabled) {
            if (amount > maxTransactionAmount) revert MaxTransactionExceeded();
            if (to != address(0) && balanceOf(to) + amount > maxWalletAmount) revert MaxWalletExceeded();
            if (from != address(0) && block.timestamp - lastTransactionTime[from] < cooldownPeriod) {
                revert CooldownNotExpired();
            }
            // Flash loan protection: check if sender received large transfer recently
            if (from != address(0) && lastLargeReceiptTime[from] != 0) {
                if (block.timestamp - lastLargeReceiptTime[from] < minHoldingPeriod) {
                    revert HoldingPeriodNotElapsed();
                }
            }
            // Update last large receipt time for recipient
            if (amount >= largeTransferThreshold) {
                lastLargeReceiptTime[to] = block.timestamp;
            }
            if (from != address(0)) {
                if (block.timestamp - lastTransactionTime[from] > transactionPeriod) {
                    transactionCount[from] = 1;
                } else {
                    transactionCount[from]++;
                    if (transactionCount[from] > maxTransactionsPerPeriod) {
                        revert TooManyTransactions();
                    }
                }
                lastTransactionTime[from] = block.timestamp;
            }
        }
    }
    
    function setBlacklist(address account, bool status) external onlyOwner {
        blacklisted[account] = status;
        emit Blacklisted(account, status);
    }
    
    function setWhitelist(address account, bool status) external onlyOwner {
        whitelisted[account] = status;
        emit Whitelisted(account, status);
    }
    
    function setAntiBotEnabled(bool enabled) external onlyOwner {
        antiBotEnabled = enabled;
        emit AntiBotToggled(enabled);
    }
    
    function setTradingEnabled(bool enabled) external onlyOwner {
        tradingEnabled = enabled;
        emit TradingToggled(enabled);
    }
    
    function setMaxTransactionAmount(uint256 newAmount) external onlyOwner {
        maxTransactionAmount = newAmount;
        emit MaxTransactionAmountUpdated(newAmount);
    }
    
    function setMaxWalletAmount(uint256 newAmount) external onlyOwner {
        maxWalletAmount = newAmount;
        emit MaxWalletAmountUpdated(newAmount);
    }
    
    function setCooldownPeriod(uint256 newPeriod) external onlyOwner {
        cooldownPeriod = newPeriod;
        emit CooldownPeriodUpdated(newPeriod);
    }
    
    function setTransactionLimits(uint256 maxPerPeriod, uint256 period) external onlyOwner {
        maxTransactionsPerPeriod = maxPerPeriod;
        transactionPeriod = period;
    }
    
    // configure flash loan protection
    function setLargeTransferProtection(uint256 threshold, uint256 holdingPeriod) external onlyOwner {
        require(threshold > 0, "Threshold must be greater than 0");
        require(holdingPeriod > 0, "Holding period must be greater than 0");
        largeTransferThreshold = threshold;
        minHoldingPeriod = holdingPeriod;
        emit LargeTransferProtectionUpdated(threshold, holdingPeriod);
    }
    
    function pause() public onlyOwner {
        _pause();
    }
    
    function unpause() public onlyOwner {
        _unpause();
    }
    
    // function mint(address to, uint256 amount) public onlyOwner nonReentrant {
    //     require(!blacklisted[to], "Cannot mint to blacklisted address");
    //     require(balanceOf(to) + amount <= maxWalletAmount, "Would exceed max wallet amount");
    //     _mint(to, amount);
    // }
    
    function mint(address to, uint256 amount) public onlyOwner whenNotPaused nonReentrant {
    require(!blacklisted[to], "Cannot mint to blacklisted address");
    require(balanceOf(to) + amount <= maxWalletAmount, "Would exceed max wallet amount");
    require(totalSupply() + amount <= MAX_SUPPLY, "Would exceed max supply");
    _mint(to, amount);
    }

    // function emergencyWithdraw(address token, address to) external onlyOwner nonReentrant {
    //     if (token == address(0)) {
    //         payable(to).transfer(address(this).balance);
    //     } else {
    //         IERC20(token).transfer(to, IERC20(token).balanceOf(address(this)));
    //     }
    // }
    function emergencyWithdraw(address token, address to) external onlyOwner nonReentrant {
       require(to != address(0), "to=0");
       if (token == address(0)) {
           (bool ok, ) = payable(to).call{value: address(this).balance}("");
           require(ok, "ETH send failed");
      } else {
          IERC20(token).safeTransfer(to, IERC20(token).balanceOf(address(this)));
      }
    }

    function getSecurityStatus(address account) external view returns (
        bool isBlacklisted,
        bool isWhitelisted,
        uint256 lastTxTime,
        uint256 txCount,
        bool canTrade
    ) {
        return (
            blacklisted[account],
            whitelisted[account],
            lastTransactionTime[account],
            transactionCount[account],
            !blacklisted[account] && tradingEnabled
        );
    }
    
    function getSecurityConfig() external view returns (
        uint256 maxTx,
        uint256 maxWallet,
        uint256 cooldown,
        uint256 maxTxPerPeriod,
        uint256 txPeriod,
        bool antiBot,
        bool trading,
        uint256 largeThreshold,
        uint256 holdingPeriod
    ) {
        return (
            maxTransactionAmount,
            maxWalletAmount,
            cooldownPeriod,
            maxTransactionsPerPeriod,
            transactionPeriod,
            antiBotEnabled,
            tradingEnabled,
            largeTransferThreshold,
            minHoldingPeriod
        );
    }
    
    function setUpgradeController(address _newController) external onlyOwner {
        require(_newController != address(0), "Invalid address");
        upgradeController = _newController;
        emit UpgradeControllerUpdated(_newController);
    }
    
    function _authorizeUpgrade(address newImplementation) internal override view {
        require(msg.sender == upgradeController, "Unauthorized upgrade");
    }
    
    function transferOwnership(address newOwner) public override onlyOwner {
        require(newOwner != address(0), "New owner cannot be zero address");
        super.transferOwnership(newOwner);
    }
    
    function renounceOwnership() public override onlyOwner {
        super.renounceOwnership();
    }


    
}