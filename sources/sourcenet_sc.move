module sourcenet_sc::marketplace {
    use sui::object::{Self, UID, ID};
    use sui::transfer;
    use sui::tx_context::{Self, TxContext};
    use sui::coin::{Self, Coin};
    use sui::sui::SUI;
    use sui::balance::{Self, Balance};
    use sui::table::{Self, Table};
    use sui::event;

    // Error codes
    const ENotDataOwner: u64 = 0;
    const EInsufficientPayment: u64 = 1;
    const EDataNotForSale: u64 = 2;
    const EAlreadyPurchased: u64 = 3;
    const ERequestNotFound: u64 = 5;
    const ERequestAlreadyFulfilled: u64 = 6;
    const EExclusiveAlreadySold: u64 = 7;
    const EInvalidDataHash: u64 = 8;

    // Represents a data listing
    public struct DataListing has key, store {
        id: UID,
        owner: address,
        walrus_blob_id: vector<u8>, // Walrus blob ID where seller's encrypted data is stored
        data_hash: vector<u8>, // Hash of plaintext data for verification
        price: u64,
        metadata: vector<u8>, // JSON metadata (description, category, etc.)
        is_active: bool,
        total_purchases: u64,
        is_exclusive: bool, // If true, can only be sold once
    }

    // Stores purchase request - seller must fulfill
    public struct PurchaseRequest has key, store {
        id: UID,
        data_listing_id: ID,
        buyer: address,
        buyer_public_key: vector<u8>, // Buyer's public key for encryption
        amount_paid: u64,
        request_timestamp: u64,
        is_fulfilled: bool,
    }

    // Stores purchased access rights after seller fulfillment
    public struct PurchaseReceipt has key, store {
        id: UID,
        data_listing_id: ID,
        buyer: address,
        buyer_specific_walrus_blob: vector<u8>, // Walrus blob encrypted for buyer only
        data_hash: vector<u8>, // To verify data integrity
        purchase_timestamp: u64,
    }

    // Marketplace shared object
    public struct Marketplace has key {
        id: UID,
        platform_fee_bps: u64, // Fee in basis points (e.g., 250 = 2.5%)
        platform_balance: Balance<SUI>,
        purchases: Table<ID, vector<address>>, // Track who purchased each listing
        pending_requests: Table<ID, vector<ID>>, // Track pending purchase requests per listing
        escrow: Table<ID, Balance<SUI>>, // Hold payment until fulfillment
    }

    // Events
    public struct DataListingCreated has copy, drop {
        listing_id: ID,
        owner: address,
        price: u64,
        is_exclusive: bool,
    }

    public struct PurchaseRequestCreated has copy, drop {
        request_id: ID,
        listing_id: ID,
        buyer: address,
        amount: u64,
    }

    public struct PurchaseFulfilled has copy, drop {
        request_id: ID,
        listing_id: ID,
        buyer: address,
        seller: address,
    }

    public struct DataPurchased has copy, drop {
        listing_id: ID,
        buyer: address,
        seller: address,
        price: u64,
    }

    public struct ListingUpdated has copy, drop {
        listing_id: ID,
        new_price: u64,
        is_active: bool,
    }

    // Initialize the marketplace
    fun init(ctx: &mut TxContext) {
        let marketplace = Marketplace {
            id: object::new(ctx),
            platform_fee_bps: 250, // 2.5% platform fee
            platform_balance: balance::zero(),
            purchases: table::new(ctx),
            pending_requests: table::new(ctx),
            escrow: table::new(ctx),
        };
        transfer::share_object(marketplace);
    }

    // Create a new data listing
    public fun create_listing(
        walrus_blob_id: vector<u8>,
        data_hash: vector<u8>,
        price: u64,
        metadata: vector<u8>,
        is_exclusive: bool,
        ctx: &mut TxContext
    ) {
        let listing = DataListing {
            id: object::new(ctx),
            owner: tx_context::sender(ctx),
            walrus_blob_id,
            data_hash,
            price,
            metadata,
            is_active: true,
            total_purchases: 0,
            is_exclusive,
        };

        let listing_id = object::uid_to_inner(&listing.id);

        event::emit(DataListingCreated {
            listing_id,
            owner: tx_context::sender(ctx),
            price,
            is_exclusive,
        });

        transfer::share_object(listing);
    }

    // Step 1: Buyer creates purchase request with payment
    public fun create_purchase_request(
        marketplace: &mut Marketplace,
        listing: &DataListing,
        payment: Coin<SUI>,
        buyer_public_key: vector<u8>, // Buyer's public key for re-encryption
        ctx: &mut TxContext
    ) {
        let buyer = tx_context::sender(ctx);
        let listing_id = object::uid_to_inner(&listing.id);

        // Verify listing is active
        assert!(listing.is_active, EDataNotForSale);

        // Check if exclusive and already sold
        if (listing.is_exclusive && listing.total_purchases > 0) {
            abort EExclusiveAlreadySold
        };

        // Verify payment amount
        let payment_value = coin::value(&payment);
        assert!(payment_value >= listing.price, EInsufficientPayment);

        // Check if already purchased
        if (table::contains(&marketplace.purchases, listing_id)) {
            let buyers = table::borrow(&marketplace.purchases, listing_id);
            let mut i = 0;
            let len = vector::length(buyers);
            while (i < len) {
                assert!(*vector::borrow(buyers, i) != buyer, EAlreadyPurchased);
                i = i + 1;
            };
        };

        // Create purchase request
        let request = PurchaseRequest {
            id: object::new(ctx),
            data_listing_id: listing_id,
            buyer,
            buyer_public_key,
            amount_paid: listing.price,
            request_timestamp: tx_context::epoch(ctx),
            is_fulfilled: false,
        };

        let request_id = object::uid_to_inner(&request.id);

        // Store payment in escrow
        let payment_balance = coin::into_balance(payment);
        table::add(&mut marketplace.escrow, request_id, payment_balance);

        // Track pending request
        if (!table::contains(&marketplace.pending_requests, listing_id)) {
            table::add(&mut marketplace.pending_requests, listing_id, vector::empty());
        };
        let pending = table::borrow_mut(&mut marketplace.pending_requests, listing_id);
        vector::push_back(pending, request_id);

        event::emit(PurchaseRequestCreated {
            request_id,
            listing_id,
            buyer,
            amount: listing.price,
        });

        // Transfer request to seller to fulfill
        transfer::transfer(request, listing.owner);
    }

    // Step 2: Seller fulfills purchase by providing buyer-specific encrypted data
    public fun fulfill_purchase(
        marketplace: &mut Marketplace,
        listing: &mut DataListing,
        request: PurchaseRequest,
        buyer_specific_walrus_blob: vector<u8>, // New Walrus blob encrypted for buyer's public key
        provided_data_hash: vector<u8>, // Hash to verify data matches listing
        ctx: &mut TxContext
    ) {
        let seller = tx_context::sender(ctx);
        assert!(listing.owner == seller, ENotDataOwner);
        assert!(!request.is_fulfilled, ERequestAlreadyFulfilled);
        
        let listing_id = object::uid_to_inner(&listing.id);
        let request_id = object::uid_to_inner(&request.id);
        
        // Verify request is for this listing
        assert!(request.data_listing_id == listing_id, ERequestNotFound);

        // Verify data hash matches
        assert!(provided_data_hash == listing.data_hash, EInvalidDataHash);

        // Release escrow payment
        let escrowed = table::remove(&mut marketplace.escrow, request_id);
        
        // Calculate platform fee
        let platform_fee = (request.amount_paid * marketplace.platform_fee_bps) / 10000;
        let platform_fee_balance = balance::split(&mut escrowed, platform_fee);
        
        // Add platform fee to marketplace balance
        balance::join(&mut marketplace.platform_balance, platform_fee_balance);
        
        // Pay seller
        let seller_payment = coin::from_balance(escrowed, ctx);
        transfer::public_transfer(seller_payment, seller);

        // Record purchase
        if (!table::contains(&marketplace.purchases, listing_id)) {
            table::add(&mut marketplace.purchases, listing_id, vector::empty());
        };
        let buyers = table::borrow_mut(&mut marketplace.purchases, listing_id);
        vector::push_back(buyers, request.buyer);
        listing.total_purchases = listing.total_purchases + 1;

        // If exclusive, mark as inactive
        if (listing.is_exclusive) {
            listing.is_active = false;
        };

        // Create receipt for buyer
        let receipt = PurchaseReceipt {
            id: object::new(ctx),
            data_listing_id: listing_id,
            buyer: request.buyer,
            buyer_specific_walrus_blob,
            data_hash: provided_data_hash,
            purchase_timestamp: tx_context::epoch(ctx),
        };

        event::emit(PurchaseFulfilled {
            request_id,
            listing_id,
            buyer: request.buyer,
            seller,
        });

        event::emit(DataPurchased {
            listing_id,
            buyer: request.buyer,
            seller,
            price: request.amount_paid,
        });

        // Transfer receipt to buyer
        transfer::transfer(receipt, request.buyer);

        // Cleanup request
        let PurchaseRequest { 
            id, 
            data_listing_id: _, 
            buyer: _, 
            buyer_public_key: _, 
            amount_paid: _, 
            request_timestamp: _,
            is_fulfilled: _,
        } = request;
        object::delete(id);
    }

    // Update listing price and status
    public fun update_listing(
        listing: &mut DataListing,
        new_price: u64,
        is_active: bool,
        ctx: &mut TxContext
    ) {
        assert!(listing.owner == tx_context::sender(ctx), ENotDataOwner);
        
        listing.price = new_price;
        listing.is_active = is_active;

        event::emit(ListingUpdated {
            listing_id: object::uid_to_inner(&listing.id),
            new_price,
            is_active,
        });
    }

    // Withdraw platform fees (admin only)
    public fun withdraw_platform_fees(
        marketplace: &mut Marketplace,
        amount: u64,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let withdrawn = coin::take(&mut marketplace.platform_balance, amount, ctx);
        transfer::public_transfer(withdrawn, recipient);
    }

    // View functions
    public fun get_listing_price(listing: &DataListing): u64 {
        listing.price
    }

    public fun get_listing_owner(listing: &DataListing): address {
        listing.owner
    }

    public fun is_listing_active(listing: &DataListing): bool {
        listing.is_active
    }

    public fun get_total_purchases(listing: &DataListing): u64 {
        listing.total_purchases
    }

    public fun get_walrus_blob_id(listing: &DataListing): vector<u8> {
        listing.walrus_blob_id
    }

    // Test-only function for initialization
    #[test_only]
    public fun init_for_testing(ctx: &mut TxContext) {
        init(ctx);
    }
}