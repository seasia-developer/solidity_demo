// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @title TestPresale
 * @notice This contract manages the presale of Test tokens with vesting functionality.
 * It is upgradeable using UUPS pattern and allows pausing, ownership transfer,
 * and reentrancy protection. It supports ERC20 token payments for the presale.
 */

import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/Ownable2StepUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract TestPresale is
    Initializable,
    Ownable2StepUpgradeable,
    ReentrancyGuardUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;

    // --- External contracts / addresses ---
    IERC20 internal TestCoin; // ERC20 token to be sold in presale
    address internal treasury; // Address to receive investment funds
    uint256 public totalcap;

    // --- Data Structures ---

    /**
     * @notice Stores information about each user participating in presale
     * @param investedAmount Total amount of investment token user has contributed
     * @param claimedToken Total Test tokens claimed by the user
     * @param investedTimestamp Timestamp when user first invested
     * @param lastClaimAmount Amount of last token claim
     * @param lastClaimTimestamp Timestamp of last token claim
     */
    struct User {
        uint256 investedAmount;
        uint256 claimedToken;
        uint256 investedTimestamp;
        uint256 lastClaimAmount;
        uint256 lastClaimTimestamp;
        uint256 allocatedTokens; // NEW: fixed Test amount (1e18) bought so far
    }

    struct PrivateUser {
        uint256 investedAmount; // total investment attributed via privateSale()
        uint256 claimedToken; // Test already claimed from private allocation
        uint256 investedTimestamp; // first time included in privateSale()
        uint256 lastClaimAmount;
        uint256 lastClaimTimestamp;
        uint256 allocatedTokens; // NEW: fixed Test amount (1e18) bought so far
    }

    /**
     * @notice Stores pre-sale configuration parameters
     * @param startDateTime Presale start timestamp
     * @param endDateTime Presale end timestamp
     * @param investmentTokenAddress ERC20 token used for investment (e.g., USDT)
     * @param totalRaisedAmount Total funds raised during presale
     * @param nonMemberMaxCap Minimum investment allowed per user
     * @param memberMaxCap Maximum investment allowed per member user
     * @param tokenPrice Price of 1 Test token in investment token
     * @param totalParticipant Total number of participants in presale
     */
    struct PreSaleParameters {
        uint256 preSaleStartTime;
        uint256 endDateTime;
        address investmentTokenAddress;
        uint256 totalRaisedAmount;
        uint256 nonMemberMaxCap;
        uint256 memberMaxCap;
        uint256 tokenPrice;
        uint256 privateSaletokenPrice;
        uint256 totalParticipant;
    }

    /**
     * @notice Stores vesting schedule parameters for presale tokens
     * @param vestingStartTime Timestamp when vesting starts
     * @param vestingDuration Total duration of vesting
     * @param vestingInterval Time interval between token releases
     * @param cliffDuration Duration of cliff period before first token release
     * @param cliffPercentage Percentage of tokens released after cliff
     */
    struct VestingParameters {
        uint256 vestingStartTime;
        uint256 vestingDuration;
        uint256 vestingInterval;
        uint256 cliffDuration;
        uint256 cliffPercentage;
    }

    struct PrivateVestingParameters {
        uint256 vestingStartTime; // when private vesting starts (TGE for private)
        uint256 vestingDuration; // total vesting duration AFTER cliff
        uint256 vestingInterval; // step size (0 => continuous; >0 => stepwise)
        uint256 cliffDuration; // time before first release
        uint256 cliffPercentage; // % released at cliff (0-100)
    }

    // Mapping to track user data
    mapping(address => User) public userDetails;
    mapping(address => bool) public isLifeTimeMember;
    // Private sale users (separate accounting to avoid double-claim)
    mapping(address => PrivateUser) public privateDetails;
    PrivateVestingParameters public privateVesting;

    // Presale and Vesting parameters
    PreSaleParameters public preSale;
    VestingParameters public vesting;
    bool publicSaleActive;
    uint256 public tgeTimestamp;

    //events
    event TGEStarted(uint256 ts, uint256 initialUnlockPct);

    event PublicSaleStarted(uint256 ts);

    event VestingScheduleUpdated(
        uint256 _vestingStartTime,
        uint256 _vestingDuration,
        uint256 _vestingInterval,
        uint256 _cliffDuration,
        uint256 _cliffPercentage
    );

    event PrivateVestingScheduleUpdated(
        uint256 vestingStartTime,
        uint256 vestingDuration,
        uint256 vestingInterval,
        uint256 cliffDuration,
        uint256 cliffPercentage
    );

    event PrivateTokensClaimed(
        address indexed user,
        uint256 amount,
        uint256 timestamp
    );

    event TokensPurchased(
        address indexed buyer,
        uint256 investmentAmount,
        uint256 tokenAmount
    );

    event TokensClaimed(
        address indexed user,
        uint256 amount,
        uint256 timestamp
    );

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @notice Initialize contract with pre-sale and vesting parameters
     * @param _owner Owner of the contract (will become the owner)
     * @param _TestCoin ERC20 token used for presale
     * @param _treasury Address receiving investment funds
     * @param _preSaleStart Presale start timestamp
     * @param _preSaleEnd Presale end timestamp
     * @param _investmentToken ERC20 token used for investment (e.g., USDT)
     * @param  _nonMemberMaxCap Minimum investment per user
     * @param  _memberMaxCap Maximum investment per normal user
     * @param _tokenPrice Price of 1 Test token in investment token
     * @param _vestingStart Vesting start timestamp
     * @param _vestingDuration Total vesting duration
     * @param _vestingInterval Interval between token releases
     * @param _cliffDuration Cliff period before first release
     * @param _cliffPercentage Percentage of tokens released after cliff
     */

    function initialize(
        address _owner,
        address _TestCoin,
        address _treasury,
        uint256 _preSaleStart,
        uint256 _preSaleEnd,
        address _investmentToken,
        uint256 _nonMemberMaxCap,
        uint256 _memberMaxCap,
        uint256 _tokenPrice,
        uint256 _vestingStart,
        uint256 _vestingDuration,
        uint256 _vestingInterval,
        uint256 _cliffDuration,
        uint256 _cliffPercentage,
        uint256 _totalcap,
        uint256 _privateSaletokenPrice
    ) public initializer {
        require(_owner != address(0), "owner = zero");
        require(_TestCoin != address(0), "token = zero");
        require(_treasury != address(0), "treasury = zero");
        require(_investmentToken != address(0), "investment token = zero");
        require(_preSaleStart < _preSaleEnd, "invalid presale dates");
        require(_cliffPercentage <= 100, "cliff % invalid");

        // Initialize upgradeable contracts
        __Ownable_init(_owner);
        __ReentrancyGuard_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        // Set token and treasury
        TestCoin = IERC20(_TestCoin);
        treasury = _treasury;
        totalcap = _totalcap;

        // Initialize PreSale parameters
        preSale = PreSaleParameters({
            preSaleStartTime: _preSaleStart,
            endDateTime: _preSaleEnd,
            investmentTokenAddress: _investmentToken,
            totalRaisedAmount: 0,
            nonMemberMaxCap: _nonMemberMaxCap,
            memberMaxCap: _memberMaxCap,
            tokenPrice: _tokenPrice,
            privateSaletokenPrice: _privateSaletokenPrice,
            totalParticipant: 0
        });

        // Initialize Vesting parameters
        vesting = VestingParameters({
            vestingStartTime: _vestingStart,
            vestingDuration: _vestingDuration,
            vestingInterval: _vestingInterval,
            cliffDuration: _cliffDuration,
            cliffPercentage: _cliffPercentage
        });
    }

    function startPublicSale() external onlyOwner whenNotPaused {
        require(!publicSaleActive, "already active");
        publicSaleActive = true;
        emit PublicSaleStarted(block.timestamp);
    }

    function startTGE(
        uint256 _initialUnlockPct
    ) external onlyOwner whenNotPaused {
        require(tgeTimestamp == 0, "TGE already started");
        require(_initialUnlockPct <= 100, "bad pct");
        tgeTimestamp = block.timestamp;

        // Make vesting start now with the immediate unlock encoded in cliffPercentage
        vesting.vestingStartTime = tgeTimestamp;
        vesting.cliffDuration = 0;
        vesting.cliffPercentage = _initialUnlockPct;

        // Close public sale at TGE
        publicSaleActive = false;

        emit TGEStarted(tgeTimestamp, _initialUnlockPct);
    }

    function updateMinAndMaxCap(
        uint256 _nonMemberMaxCap,
        uint256 _memberMaxCap
    ) external onlyOwner returns (bool) {
        preSale.nonMemberMaxCap = _nonMemberMaxCap;
        preSale.memberMaxCap = _memberMaxCap;
        return true;
    }

    function presale(
        uint256 _investmentAmount
    ) external nonReentrant whenNotPaused {
        require(
            block.timestamp >= preSale.preSaleStartTime,
            "Presale has not started yet"
        );
        require(block.timestamp <= preSale.endDateTime, "Presale has ended");
        require(publicSaleActive, "public sale not active");
        require(tgeTimestamp == 0, "sale closed: TGE started");

        User storage user = userDetails[msg.sender];
        uint256 oldTokenAmount = (user.investedAmount * 1e18) /
            preSale.tokenPrice;

        uint256 tokenAmount = (_investmentAmount * 1e18) / preSale.tokenPrice;
        require(
            tokenAmount > 0,
            "Investment amount too low for token purchase"
        );

        if (isLifeTimeMember[msg.sender]) {
            require(
                (tokenAmount + oldTokenAmount) <= preSale.memberMaxCap,
                "Exceeds max token purchase limit for lifetime members"
            );
        } else {
            require(
                (tokenAmount + oldTokenAmount) <= preSale.nonMemberMaxCap,
                "Exceeds max token purchase limit for non-lifetime members"
            );
        }

        require(
            (totalcap -
                ((preSale.totalRaisedAmount * 1e18) / preSale.tokenPrice)) >=
                tokenAmount,
            "Max limit reached"
        );
        if (
            user.investedAmount == 0 &&
            privateDetails[msg.sender].investedAmount == 0
        ) {
            preSale.totalParticipant++;
        }

        user.investedAmount += _investmentAmount;
        user.investedTimestamp = block.timestamp;
        preSale.totalRaisedAmount += _investmentAmount;

        IERC20(preSale.investmentTokenAddress).safeTransferFrom(
            msg.sender,
            treasury,
            _investmentAmount
        );

        user.allocatedTokens += tokenAmount; // NEW: freeze tokens bought

        user.claimedToken = 0;
        user.lastClaimAmount = 0;
        user.lastClaimTimestamp = 0;

        emit TokensPurchased(msg.sender, _investmentAmount, tokenAmount);
    }

    // function presaleUSDT(
    //     address[] calldata _usdtUserAddresses,
    //     uint256[] calldata _investmentAmounts
    // ) external nonReentrant whenNotPaused onlyOwner {
    //     require(
    //         _usdtUserAddresses.length == _investmentAmounts.length,
    //         "Array length mismatch"
    //     );
    //     require(_usdtUserAddresses.length <= 100, "Batch size exceeds 100");

    //     for (uint256 i = 0; i < _usdtUserAddresses.length; i++) {
    //         address userAddr = _usdtUserAddresses[i];
    //         uint256 investAmount = _investmentAmounts[i];

    //         User storage user = userDetails[userAddr];

    //         uint256 tokenAmount = (investAmount * 1e18) / preSale.tokenPrice;
    //         require(tokenAmount > 0, "Investment too low for token purchase");
    //         require(
    //             (totalcap - preSale.totalRaisedAmount) >= tokenAmount,
    //             "Max limit reached"
    //         );

    //         if (
    //             user.investedAmount == 0 &&
    //             privateDetails[userAddr].investedAmount == 0
    //         ) {
    //             preSale.totalParticipant++;
    //         }

    //         user.investedAmount += investAmount;
    //         user.investedTimestamp = block.timestamp;
    //         preSale.totalRaisedAmount += investAmount;

    //         user.claimedToken = 0;
    //         user.lastClaimAmount = 0;
    //         user.lastClaimTimestamp = 0;

    //         emit TokensPurchased(userAddr, investAmount, tokenAmount);
    //     }
    // }

    function emergencyWithdrawTokens(
        address _token,
        address _to,
        uint256 _amount
    ) external onlyOwner {
        require(_to != address(0), "Invalid recipient address");

        IERC20(_token).safeTransfer(_to, _amount);
    }

    function registerMember(
        address[] calldata _users,
        bool[] calldata _flags
    ) external onlyOwner {
        require(_users.length == _flags.length, "Array length mismatch");
        require(_users.length <= 100, "Batch size exceeds 100");

        for (uint256 i = 0; i < _users.length; i++) {
            isLifeTimeMember[_users[i]] = _flags[i];
        }
    }

    function privateSale(
        address[] calldata _buyers,
        uint256[] calldata _amounts,
        bool[] calldata isPrivateSale
    ) external onlyOwner nonReentrant whenNotPaused {
        uint256 len = _buyers.length;
        uint256 lenAmount = _amounts.length;
        uint256 lenBool = isPrivateSale.length;
        require(len == lenAmount && len > 0, "bad input");
        require(lenAmount == lenBool && lenAmount > 0, "bad input");
        require(len == lenBool && lenBool > 0, "bad input");
        require(preSale.tokenPrice > 0, "price=0");
        require(treasury != address(0), "treasury=0");
        require(
            preSale.investmentTokenAddress != address(0),
            "investment token=0"
        );

        for (uint256 i = 0; i < len; i++) {
            address buyer = _buyers[i];
            uint256 amount = _amounts[i];

            require(buyer != address(0), "buyer=0");
            require(amount > 0, "amount=0");
            uint256 tokenAmount;
            if (isPrivateSale[i]) {
                tokenAmount = (amount * 1e18) / preSale.privateSaletokenPrice;
            } else {
                tokenAmount = (amount * 1e18) / preSale.tokenPrice;
                preSale.totalRaisedAmount += tokenAmount;

            }
            require(tokenAmount > 0, "too small");

            if (
                userDetails[buyer].investedAmount == 0 &&
                privateDetails[buyer].investedAmount == 0
            ) {
                preSale.totalParticipant += 1;
            }

            PrivateUser storage p = privateDetails[buyer];
            p.allocatedTokens += tokenAmount; // NEW: freeze new tokens bought

            p.investedAmount += amount;
            preSale.totalRaisedAmount += amount;

            emit TokensPurchased(buyer, amount, tokenAmount);
        }
    }

    function claimPrivate() external nonReentrant whenNotPaused {
        PrivateUser storage u = privateDetails[msg.sender];
        require(u.investedAmount > 0, "no private investment");
        require(privateVesting.vestingStartTime > 0, "private vesting not set");

        // uint256 totalTokens = _toTokenAmount(u.investedAmount);
        uint256 totalTokens = u.allocatedTokens;

        uint256 vested = _vestedAmount(
            totalTokens,
            privateVesting.vestingStartTime,
            privateVesting.vestingDuration,
            privateVesting.vestingInterval,
            privateVesting.cliffDuration,
            privateVesting.cliffPercentage,
            block.timestamp
        );
        uint256 claimable = vested > u.claimedToken
            ? vested - u.claimedToken
            : 0;
        require(claimable > 0, "nothing to claim");

        u.claimedToken += claimable;
        u.lastClaimAmount = claimable;
        u.lastClaimTimestamp = block.timestamp;

        require(
            TestCoin.balanceOf(address(this)) >= claimable,
            "insufficient Test"
        );
        TestCoin.safeTransfer(msg.sender, claimable);

        emit PrivateTokensClaimed(msg.sender, claimable, block.timestamp);
    }

    function claimablePrivateOf(address account) public view returns (uint256) {
        uint256 vested = vestedPrivateAmountAt(account, block.timestamp);
        uint256 already = privateDetails[account].claimedToken;
        if (vested <= already) return 0;
        return vested - already;
    }

    function claimPublic() external nonReentrant whenNotPaused {
        User storage u = userDetails[msg.sender];
        require(u.investedAmount > 0, "no public investment");
        require(vesting.vestingStartTime > 0, "vesting not set");

        uint256 amount = claimableOf(msg.sender);
        require(amount > 0, "nothing to claim");

        // Effects
        u.claimedToken += amount;
        u.lastClaimAmount = amount;
        u.lastClaimTimestamp = block.timestamp;

        // Interactions
        require(
            TestCoin.balanceOf(address(this)) >= amount,
            "insufficient Test balance"
        );
        TestCoin.safeTransfer(msg.sender, amount);

        emit TokensClaimed(msg.sender, amount, block.timestamp);
    }

    function claimableOf(address account) public view returns (uint256) {
        uint256 vested = vestedAmountAt(account, block.timestamp);
        uint256 already = userDetails[account].claimedToken;
        return vested > already ? (vested - already) : 0;
    }

    function vestedAmountAt(
        address account,
        uint256 ts
    ) public view returns (uint256) {
        // uint256 totalTokens = _toTokenAmount(
        //     userDetails[account].investedAmount
        // );
        uint256 totalTokens = userDetails[account].allocatedTokens;

        return
            _vestedAmount(
                totalTokens,
                vesting.vestingStartTime,
                vesting.vestingDuration,
                vesting.vestingInterval,
                vesting.cliffDuration,
                vesting.cliffPercentage,
                ts
            );
    }

    function vestedPrivateAmountAt(
        address account,
        uint256 ts
    ) public view returns (uint256) {
        // uint256 totalTokens = _toTokenAmount(
        //     privateDetails[account].investedAmount
        // );
        uint256 totalTokens = privateDetails[account].allocatedTokens;
        return
            _vestedAmount(
                totalTokens,
                privateVesting.vestingStartTime,
                privateVesting.vestingDuration,
                privateVesting.vestingInterval,
                privateVesting.cliffDuration,
                privateVesting.cliffPercentage,
                ts
            );
    }

    function _toTokenAmount(
        uint256 investment
    ) internal view returns (uint256) {
        return (investment * 1e18) / preSale.tokenPrice;
    }

    function _vestedAmount(
        uint256 total, // total token allocation
        uint256 start, // vesting start (TGE)
        uint256 duration, // vesting duration (post-cliff)
        uint256 interval, // step size (0 => continuous)
        uint256 cliff, // cliff duration
        uint256 cliffPct, // initial % unlocked at cliff
        uint256 ts // current timestamp to evaluate at
    ) internal pure returns (uint256) {
        if (total == 0) return 0;
        if (ts < start + cliff) return 0;

        if (duration == 0) return total; // everything unlocked at/after cliff

        uint256 initial = (total * cliffPct) / 100;

        uint256 elapsed = ts - (start + cliff);
        if (elapsed > duration) elapsed = duration;

        // Optional stepwise vesting
        if (interval > 0) {
            elapsed = (elapsed / interval) * interval;
        }

        uint256 linear = ((total - initial) * elapsed) / duration;
        uint256 vested = initial + linear;
        if (vested > total) vested = total;
        return vested;
    }

    function updateVestingSchedule(
        uint256 _vestingStartTime,
        uint256 _vestingDuration,
        uint256 _vestingInterval,
        uint256 _cliffDuration,
        uint256 _cliffPercentage
    ) external onlyOwner returns (bool) {
        // require(
        //     vesting.vestingStartTime > block.timestamp,
        //     "Vesting has already started"
        // );
        require(
            vesting.vestingStartTime == 0 ||
                block.timestamp < vesting.vestingStartTime,
            "Vesting has already started"
        );

        require(_cliffPercentage <= 100, "cliff % invalid");
        vesting = VestingParameters({
            vestingStartTime: _vestingStartTime,
            vestingDuration: _vestingDuration,
            vestingInterval: _vestingInterval,
            cliffDuration: _cliffDuration,
            cliffPercentage: _cliffPercentage
        });

        emit VestingScheduleUpdated(
            _vestingStartTime,
            _vestingDuration,
            _vestingInterval,
            _cliffDuration,
            _cliffPercentage
        );
        return true;
    }

    function updatePrivateVestingSchedule(
        uint256 _vestingStartTime,
        uint256 _vestingDuration,
        uint256 _vestingInterval,
        uint256 _cliffDuration,
        uint256 _cliffPercentage
    ) external onlyOwner returns (bool) {
        require(_cliffPercentage <= 100, "cliff % invalid");
        // Disallow changing after start (mirrors your public update rule)
        require(
            privateVesting.vestingStartTime == 0 ||
                block.timestamp < privateVesting.vestingStartTime,
            "Vesting has already started"
        );

        privateVesting = PrivateVestingParameters({
            vestingStartTime: _vestingStartTime,
            vestingDuration: _vestingDuration,
            vestingInterval: _vestingInterval,
            cliffDuration: _cliffDuration,
            cliffPercentage: _cliffPercentage
        });

        emit PrivateVestingScheduleUpdated(
            _vestingStartTime,
            _vestingDuration,
            _vestingInterval,
            _cliffDuration,
            _cliffPercentage
        );

        return true;
    }

    function updatePresaleStartTime(
        uint256 _preSaleStart
    ) external onlyOwner returns (bool) {
        require(_preSaleStart < preSale.endDateTime, "invalid presale start");
        preSale.preSaleStartTime = _preSaleStart;
        return true;
    }

    function updatePresaleEndTime(
        uint256 _preSaleEnd
    ) external onlyOwner returns (bool) {
        require(_preSaleEnd > preSale.preSaleStartTime, "invalid presale end");
        preSale.endDateTime = _preSaleEnd;
        return true;
    }

    function updateInvestmentTokenAndPrice(
        address _investmentToken,
        uint256 _tokenPrice
    ) external onlyOwner returns (bool) {
        require(_investmentToken != address(0), "investment token = zero");
        require(_tokenPrice > 0, "token price = zero");

        preSale.investmentTokenAddress = _investmentToken;
        preSale.tokenPrice = _tokenPrice;
        return true;
    }

    function updatePresaleDates(
        uint256 _preSaleStart,
        uint256 _preSaleEnd
    ) external onlyOwner returns (bool) {
        require(_preSaleStart < _preSaleEnd, "invalid presale dates");
        preSale.preSaleStartTime = _preSaleStart;
        preSale.endDateTime = _preSaleEnd;
        return true;
    }

    function updateInvestmentToken(
        address _investmentToken
    ) external onlyOwner returns (bool) {
        require(_investmentToken != address(0), "investment token = zero");
        preSale.investmentTokenAddress = _investmentToken;
        return true;
    }
    function updateTokenPrice(
        uint256 _tokenPrice
    ) external onlyOwner returns (bool) {
        require(_tokenPrice > 0, "token price = zero");

        preSale.tokenPrice = _tokenPrice;
        return true;
    }

    function getTotalRaisedAmount() external view returns (uint256) {
        return preSale.totalRaisedAmount;
    }

    function getInvestmentTokenAddress() external view returns (address) {
        return preSale.investmentTokenAddress;
    }
    function getTokenPrice() external view returns (uint256) {
        return preSale.tokenPrice;
    }
    function getMemberCap() external view returns (uint256) {
        return preSale.memberMaxCap;
    }
    function getnontMemberCap() external view returns (uint256) {
        return preSale.nonMemberMaxCap;
    }
    function getVestingParameters()
        external
        view
        returns (VestingParameters memory)
    {
        return vesting;
    }
    function getPresaleParameters()
        external
        view
        returns (PreSaleParameters memory)
    {
        return preSale;
    }

    function updateTreasure(
        address _newtresur
    ) external onlyOwner returns (bool) {
        require(_newtresur != address(0), "treasury = zero");
        treasury = _newtresur;
        return true;
    }

    /**
     * @notice Authorizes contract upgrades
     * @dev Required by UUPSUpgradeable, restricted to owner
     * @param newImplementation Address of new implementation contract
     */
    function _authorizeUpgrade(
        address newImplementation
    ) internal override onlyOwner {}
}
