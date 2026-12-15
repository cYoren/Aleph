/// F-Droid build stand-in for `package:in_app_purchase`.
///
/// The F-Droid recipe copies this file over `lib/core/purchase_platform.dart`
/// and removes the plugin from `pubspec.yaml`. Only the types and members
/// `lib/core/support_service.dart` uses are declared here. The store is never
/// available and the purchase stream is empty, so no tip can be offered or
/// bought.
library;

enum PurchaseStatus { pending, purchased, restored, error, canceled }

class ProductDetails {
  const ProductDetails({
    required this.id,
    required this.price,
    this.title = '',
    this.description = '',
  });

  final String id;
  final String price;
  final String title;
  final String description;
}

class ProductDetailsResponse {
  const ProductDetailsResponse({
    required this.productDetails,
    this.notFoundIDs = const <String>[],
  });

  final List<ProductDetails> productDetails;
  final List<String> notFoundIDs;
}

class PurchaseParam {
  const PurchaseParam({required this.productDetails});

  final ProductDetails productDetails;
}

class PurchaseDetails {
  const PurchaseDetails({
    required this.productID,
    required this.status,
    this.pendingCompletePurchase = false,
  });

  final String productID;
  final PurchaseStatus status;
  final bool pendingCompletePurchase;
}

class InAppPurchase {
  InAppPurchase._();

  static final InAppPurchase instance = InAppPurchase._();

  Stream<List<PurchaseDetails>> get purchaseStream =>
      const Stream<List<PurchaseDetails>>.empty();

  Future<bool> isAvailable() async => false;

  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      const ProductDetailsResponse(productDetails: <ProductDetails>[]);

  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async => false;

  Future<void> completePurchase(PurchaseDetails purchase) async {}
}
