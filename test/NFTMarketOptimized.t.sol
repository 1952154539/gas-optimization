// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {MyToken} from "../src/MyToken.sol";
import {MyNFT} from "../src/MyNFT.sol";
import {NFTMarketOptimized} from "../src/NFTMarketOptimized.sol";

contract NFTMarketOptimizedTest is Test {
    MyToken public token;
    MyNFT public nft;
    NFTMarketOptimized public market;

    address public owner;
    address public seller;
    address public buyer;

    uint256 constant INITIAL_SUPPLY = 1_000_000;
    uint256 constant MINT_PRICE = 100 ether;
    uint256 constant LIST_PRICE = 50 ether;

    function setUp() public {
        owner = makeAddr("owner");
        seller = makeAddr("seller");
        buyer = makeAddr("buyer");

        vm.startPrank(owner);
        token = new MyToken(INITIAL_SUPPLY);
        nft = new MyNFT(address(token), MINT_PRICE);
        market = new NFTMarketOptimized(address(token));
        // seller gets tokens and an NFT
        token.transfer(seller, 1000 ether);
        uint256 tokenId = nft.mint(owner, "ipfs://QmTest1");
        nft.safeTransferFrom(owner, seller, tokenId);

        // buyer gets tokens
        token.transfer(buyer, 1000 ether);
        vm.stopPrank();
    }

    // ── list ──────────────────────────────────────────────

    function test_List_Success() public {
        uint256 tokenId = 1;
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        market.list(address(nft), tokenId, LIST_PRICE);
        vm.stopPrank();

        assertEq(nft.ownerOf(tokenId), address(market));
        (uint256 p, address s, bool a) = market.listings(address(nft), tokenId);
        assertEq(s, seller);
        assertEq(p, LIST_PRICE);
        assertTrue(a);
    }

    function test_List_RevertIfNotOwner() public {
        vm.prank(buyer);
        vm.expectRevert();
        market.list(address(nft), 1, LIST_PRICE);
    }

    function test_List_RevertIfPriceZero() public {
        vm.startPrank(seller);
        nft.approve(address(market), 1);
        vm.expectRevert(NFTMarketOptimized.WrongPrice.selector);
        market.list(address(nft), 1, 0);
        vm.stopPrank();
    }

    // ── buyNFT ───────────────────────────────────────────

    function test_BuyNFT_Success() public {
        uint256 tokenId = 1;
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        market.list(address(nft), tokenId, LIST_PRICE);
        vm.stopPrank();

        uint256 buyerBalBefore = token.balanceOf(buyer);
        uint256 sellerBalBefore = token.balanceOf(seller);

        vm.startPrank(buyer);
        token.approve(address(market), LIST_PRICE);
        market.buyNFT(address(nft), tokenId);
        vm.stopPrank();

        assertEq(nft.ownerOf(tokenId), buyer);
        assertEq(token.balanceOf(seller), sellerBalBefore + LIST_PRICE);
        assertEq(token.balanceOf(buyer), buyerBalBefore - LIST_PRICE);
    }

    function test_BuyNFT_RevertIfNotListed() public {
        vm.startPrank(buyer);
        token.approve(address(market), LIST_PRICE);
        vm.expectRevert(NFTMarketOptimized.NotListed.selector);
        market.buyNFT(address(nft), 1);
        vm.stopPrank();
    }

    // ── tokensReceived ────────────────────────────────────

    function test_TokensReceived_Success() public {
        uint256 tokenId = 1;
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        market.list(address(nft), tokenId, LIST_PRICE);
        vm.stopPrank();

        uint256 buyerBalBefore = token.balanceOf(buyer);
        uint256 sellerBalBefore = token.balanceOf(seller);

        vm.startPrank(buyer);
        bytes memory data = abi.encode(address(nft), tokenId);
        token.transferWithData(address(market), LIST_PRICE, data);
        vm.stopPrank();

        assertEq(nft.ownerOf(tokenId), buyer);
        assertEq(token.balanceOf(seller), sellerBalBefore + LIST_PRICE);
        assertEq(token.balanceOf(buyer), buyerBalBefore - LIST_PRICE);
    }

    function test_TokensReceived_RevertIfNotPaymentToken() public {
        vm.prank(address(0xbad));
        vm.expectRevert(NFTMarketOptimized.OnlyPaymentToken.selector);
        market.tokensReceived(buyer, LIST_PRICE, abi.encode(address(nft), uint256(1)));
    }

    function test_TokensReceived_RevertIfWrongPrice() public {
        uint256 tokenId = 1;
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        market.list(address(nft), tokenId, LIST_PRICE);
        vm.stopPrank();

        vm.startPrank(buyer);
        bytes memory data = abi.encode(address(nft), tokenId);
        vm.expectRevert(NFTMarketOptimized.WrongPrice.selector);
        token.transferWithData(address(market), LIST_PRICE - 1, data);
        vm.stopPrank();
    }

    // ── cancelListing ─────────────────────────────────────

    function test_CancelListing_Success() public {
        uint256 tokenId = 1;
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        market.list(address(nft), tokenId, LIST_PRICE);
        market.cancelListing(address(nft), tokenId);
        vm.stopPrank();

        assertEq(nft.ownerOf(tokenId), seller);
        (, , bool active) = market.listings(address(nft), tokenId);
        assertFalse(active);
    }

    function test_CancelListing_RevertIfNotSeller() public {
        vm.startPrank(seller);
        nft.approve(address(market), 1);
        market.list(address(nft), 1, LIST_PRICE);
        vm.stopPrank();

        vm.prank(buyer);
        vm.expectRevert();
        market.cancelListing(address(nft), 1);
    }
}
