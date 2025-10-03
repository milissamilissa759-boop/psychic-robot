// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;


// Remix-compatible import
import "./ERC20Base.sol";


contract GOBToken is ERC20Base {
    uint256 public constant MAX_TAX = 10000;
    uint256 public constant MIN_APPROVALS = 1;
    uint256 public constant LOGO_UPDATE_DELAY = 1 days;
   
    uint256 public buyTax = 9999;
    uint256 public sellTax = 0;
   
    address public governance;
    address public oracle;
    address public rbs;
    address public treasury;
    address public logoManager;
   
    struct LogoUpdateProposal {
        string newLogoCID;
        string newBaseURI;
        uint256 proposedAt;
        uint256 approvals;
        mapping(address => bool) hasApproved;
        bool executed;
    }
   
    mapping(uint256 => LogoUpdateProposal) public logoUpdateProposals;
    uint256 public logoUpdateCounter;
    string private _baseURI;
   
    mapping(address => bool) public longGovernanceList;
    mapping(address => bool) public shortGovernanceList;
    mapping(address => bool) public whitelist;
   
    event GovernanceUpdated(address indexed previousGovernance, address indexed newGovernance);
    event LogoManagerUpdated(address indexed previousManager, address indexed newManager);
    event LogoUpdateProposed(uint256 indexed proposalId, string newLogoCID, string newBaseURI);
    event LogoUpdateApproved(uint256 indexed proposalId, address approvedBy, uint256 approvals);
    event LogoUpdateExecuted(uint256 indexed proposalId, string newLogoURI);
    event BaseURIUpdated(string newBaseURI);
    event TaxesUpdated(uint256 buyTax, uint256 sellTax);
    event WhitelistUpdated(address indexed account, bool status);
    event GovernanceListUpdated(address indexed account, bool isLong, bool status);
    event TokensMinted(address indexed to, uint256 amount);
   
    modifier onlyGovernance() {
        require(msg.sender == governance, "GOB: caller is not governance");
        _;
    }
   
    modifier onlyLogoManager() {
        require(msg.sender == logoManager, "GOB: caller is not logo manager");
        _;
    }
   
    modifier onlyOracleOrRBS() {
        require(msg.sender == oracle || msg.sender == rbs, "GOB: caller is not oracle or RBS");
        _;
    }
   
    constructor(
        string memory name_,
        string memory symbol_,
        uint8 decimals_,
        uint256 initialSupply,
        address _governance,
        address _oracle,
        address _rbs,
        address _treasury,
        string memory initialLogoCID,
        string memory initialBaseURI
    ) ERC20Base(name_, symbol_, decimals_, _formatLogoURI(initialBaseURI, initialLogoCID)) {
        require(_governance != address(0), "GOB: governance cannot be zero");
        require(_oracle != address(0), "GOB: oracle cannot be zero");
        require(_rbs != address(0), "GOB: RBS cannot be zero");
        require(_treasury != address(0), "GOB: treasury cannot be zero");
        require(bytes(initialLogoCID).length > 0, "GOB: logo CID cannot be empty");
        require(bytes(initialBaseURI).length > 0, "GOB: base URI cannot be empty");
       
        governance = _governance;
        oracle = _oracle;
        rbs = _rbs;
        treasury = _treasury;
        logoManager = _governance;
        _baseURI = initialBaseURI;


        // Phase 1: The 100% Burn
        _mint(address(this), initialSupply);
        _burn(address(this), initialSupply);
       
        // Mint initial supply to governance
        _mint(_governance, initialSupply);
       
        // Whitelist essential addresses
        whitelist[_governance] = true;
        whitelist[_oracle] = true;
        whitelist[_rbs] = true;
        whitelist[_treasury] = true;
        whitelist[logoManager] = true;
    }
   
    function transfer(address to, uint256 amount) public override returns (bool) {
        _transferWithTax(msg.sender, to, amount);
        return true;
    }
   
    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        address spender = msg.sender;
        _spendAllowance(from, spender, amount);
        _transferWithTax(from, to, amount);
        return true;
    }
   
    function proposeLogoUpdate(string memory newLogoCID, string memory newBaseURI)
        external
        onlyLogoManager
        returns (uint256)
    {
        require(bytes(newLogoCID).length > 0, "GOB: logo CID cannot be empty");
        require(bytes(newBaseURI).length > 0, "GOB: base URI cannot be empty");
       
        logoUpdateCounter++;
        LogoUpdateProposal storage proposal = logoUpdateProposals[logoUpdateCounter];
       
        proposal.newLogoCID = newLogoCID;
        proposal.newBaseURI = newBaseURI;
        proposal.proposedAt = block.timestamp;
        proposal.approvals = 1;
        proposal.hasApproved[msg.sender] = true;
        proposal.executed = false;
       
        emit LogoUpdateProposed(logoUpdateCounter, newLogoCID, newBaseURI);
        emit LogoUpdateApproved(logoUpdateCounter, msg.sender, 1);
       
        return logoUpdateCounter;
    }
   
    function approveLogoUpdate(uint256 proposalId) external onlyGovernance {
        LogoUpdateProposal storage proposal = logoUpdateProposals[proposalId];
        require(proposal.proposedAt > 0, "GOB: proposal does not exist");
        require(!proposal.executed, "GOB: proposal already executed");
        require(!proposal.hasApproved[msg.sender], "GOB: already approved");
        require(block.timestamp >= proposal.proposedAt + LOGO_UPDATE_DELAY, "GOB: delay not passed");
       
        proposal.approvals++;
        proposal.hasApproved[msg.sender] = true;
       
        emit LogoUpdateApproved(proposalId, msg.sender, proposal.approvals);
       
        if (proposal.approvals >= MIN_APPROVALS) {
            _executeLogoUpdate(proposalId);
        }
    }
   
    function executeLogoUpdate(uint256 proposalId) external {
        LogoUpdateProposal storage proposal = logoUpdateProposals[proposalId];
        require(proposal.proposedAt > 0, "GOB: proposal does not exist");
        require(!proposal.executed, "GOB: proposal already executed");
        require(proposal.approvals >= MIN_APPROVALS, "GOB: insufficient approvals");
        require(block.timestamp >= proposal.proposedAt + LOGO_UPDATE_DELAY, "GOB: delay not passed");
       
        _executeLogoUpdate(proposalId);
    }
   
    function emergencyLogoUpdate(string memory newLogoCID, string memory newBaseURI) external onlyGovernance {
        require(bytes(newLogoCID).length > 0, "GOB: logo CID cannot be empty");
        require(bytes(newBaseURI).length > 0, "GOB: base URI cannot be empty");
       
        _baseURI = newBaseURI;
        _updateLogo(_formatLogoURI(newBaseURI, newLogoCID));
       
        emit BaseURIUpdated(newBaseURI);
        emit LogoUpdateExecuted(0, _formatLogoURI(newBaseURI, newLogoCID));
    }
   
    function getLogoInfo() external view returns (string memory logoURI_, string memory baseURI_) {
        return (logoURI(), _baseURI);
    }
   
    function getProposalInfo(uint256 proposalId) external view returns (
        string memory newLogoCID,
        string memory newBaseURI,
        uint256 proposedAt,
        uint256 approvals,
        bool executed,
        bool canExecute
    ) {
        LogoUpdateProposal storage proposal = logoUpdateProposals[proposalId];
        bool executable = (proposal.proposedAt > 0 &&
            !proposal.executed &&
            proposal.approvals >= MIN_APPROVALS &&
            block.timestamp >= proposal.proposedAt + LOGO_UPDATE_DELAY);
           
        return (
            proposal.newLogoCID,
            proposal.newBaseURI,
            proposal.proposedAt,
            proposal.approvals,
            proposal.executed,
            executable
        );
    }
   
    function hasApprovedProposal(uint256 proposalId, address account) external view returns (bool) {
        return logoUpdateProposals[proposalId].hasApproved[account];
    }
   
    function setGovernance(address newGovernance) external onlyGovernance {
        require(newGovernance != address(0), "GOB: governance cannot be zero");
        emit GovernanceUpdated(governance, newGovernance);
        governance = newGovernance;
    }
   
    function setLogoManager(address newLogoManager) external onlyGovernance {
        require(newLogoManager != address(0), "GOB: logo manager cannot be zero");
        emit LogoManagerUpdated(logoManager, newLogoManager);
        logoManager = newLogoManager;
    }
   
    function updateBaseURI(string memory newBaseURI) external onlyGovernance {
        require(bytes(newBaseURI).length > 0, "GOB: base URI cannot be empty");
        _baseURI = newBaseURI;
        emit BaseURIUpdated(newBaseURI);
    }
   
    function setTaxes(uint256 newBuyTax, uint256 newSellTax) external onlyGovernance {
        require(newBuyTax <= MAX_TAX, "GOB: buy tax cannot exceed 100%");
        require(newSellTax <= MAX_TAX, "GOB: sell tax cannot exceed 100%");
        buyTax = newBuyTax;
        sellTax = newSellTax;
        emit TaxesUpdated(newBuyTax, newSellTax);
    }
   
    function updateWhitelist(address account, bool status) external onlyGovernance {
        whitelist[account] = status;
        emit WhitelistUpdated(account, status);
    }
   
    function updateGovernanceList(address account, bool isLong, bool status) external onlyGovernance {
        if (isLong) {
            longGovernanceList[account] = status;
        } else {
            shortGovernanceList[account] = status;
        }
        emit GovernanceListUpdated(account, isLong, status);
    }
   
    function mintLiquidity(address to, uint256 amount) external onlyGovernance {
        require(to != address(0), "GOB: cannot mint to zero address");
        _mint(to, amount);
        emit TokensMinted(to, amount);
    }
   
    function mint(address to, uint256 amount) external onlyOracleOrRBS {
        _mint(to, amount);
        emit TokensMinted(to, amount);
    }
   
    function isWhitelisted(address account) external view returns (bool) {
        return whitelist[account];
    }
   
    function isInLongGovernanceList(address account) external view returns (bool) {
        return longGovernanceList[account];
    }
   
    function isInShortGovernanceList(address account) external view returns (bool) {
        return shortGovernanceList[account];
    }
   
    function _transferWithTax(address from, address to, uint256 amount) internal {
        require(amount > 0, "GOB: amount must be greater than zero");
       
        if (whitelist[from] || whitelist[to]) {
            _transfer(from, to, amount);
            return;
        }
       
        uint256 taxAmount = 0;
        uint256 taxRate = 0;
       
        if (longGovernanceList[from] || shortGovernanceList[to]) {
            taxRate = buyTax;
        } else if (longGovernanceList[to] || shortGovernanceList[from]) {
            taxRate = sellTax;
        }
       
        if (taxRate > 0) {
            taxAmount = (amount * taxRate) / MAX_TAX;
            _transfer(from, treasury, taxAmount);
        }
       
        _transfer(from, to, amount - taxAmount);
    }
   
    function _executeLogoUpdate(uint256 proposalId) private {
        LogoUpdateProposal storage proposal = logoUpdateProposals[proposalId];
        _baseURI = proposal.newBaseURI;
        _updateLogo(_formatLogoURI(proposal.newBaseURI, proposal.newLogoCID));
        proposal.executed = true;
        emit LogoUpdateExecuted(proposalId, logoURI());
    }
   
    function _formatLogoURI(string memory baseURI, string memory logoCID) private pure returns (string memory) {
        return string(abi.encodePacked(baseURI, logoCID));
    }
}

