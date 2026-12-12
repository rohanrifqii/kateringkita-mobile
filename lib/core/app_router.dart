import 'package:flutter/material.dart';

import '../screens/ai/ai_assistant_screen.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/reset_password_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/auth/verify_code_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/home/product_detail_screen.dart';
import '../screens/home/search_screen.dart';
import '../screens/home/store_profile_screen.dart';
import '../screens/liked/liked_screen.dart';
import '../screens/navigation/main_navigation_screen.dart';
import '../screens/orders/active_orders_screen.dart';
import '../screens/orders/checkout_screen.dart';
import '../screens/orders/completed_orders_screen.dart';
import '../screens/orders/order_detail_screen.dart';
import '../screens/orders/orders_screen.dart';
import '../screens/orders/payment_screen.dart';
import '../screens/orders/whatsapp_generator_screen.dart';
import '../screens/home/notification_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/splash/server_offline_screen.dart';
import '../screens/splash/splash_screen.dart';
import 'app_routes.dart';

/// Central route table for the app.
class AppRouter {
  AppRouter._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static const String initialRoute = AppRoutes.splash;

  static final Map<String, WidgetBuilder> routes = {
    AppRoutes.splash: (context) => const SplashScreen(),
    AppRoutes.serverOffline: (context) => const ServerOfflineScreen(),
    AppRoutes.login: (context) => const LoginScreen(),
    AppRoutes.signUp: (context) => const SignUpScreen(),
    AppRoutes.forgotPassword: (context) => const ForgotPasswordScreen(),
    AppRoutes.verifyCode: (context) => const VerifyCodeScreen(),
    AppRoutes.resetPassword: (context) => const ResetPasswordScreen(),
    AppRoutes.mainNav: (context) {
      final args = ModalRoute.of(context)?.settings.arguments;
      int initialIndex = 0;
      if (args is int) {
        initialIndex = args;
      } else if (args is Map && args['initialIndex'] is int) {
        initialIndex = args['initialIndex'] as int;
      }
      return MainNavigationScreen(initialIndex: initialIndex);
    },
    AppRoutes.home: (context) => const HomeScreen(),
    AppRoutes.search: (context) => const SearchScreen(),
    AppRoutes.productDetail: (context) => const ProductDetailScreen(),
    AppRoutes.storeProfile: (context) => const StoreProfileScreen(),
    AppRoutes.checkout: (context) => const CheckoutScreen(),
    AppRoutes.payment: (context) => const PaymentScreen(),
    AppRoutes.whatsappGenerator: (context) => const WhatsAppGeneratorScreen(),
    AppRoutes.aiAssistant: (context) => const AIAssistantScreen(),
    AppRoutes.orders: (context) => const OrdersScreen(),
    AppRoutes.orderDetail: (context) => const OrderDetailScreen(),
    AppRoutes.activeOrders: (context) => const ActiveOrdersScreen(),
    AppRoutes.completedOrders: (context) => const CompletedOrdersScreen(),
    AppRoutes.liked: (context) => const LikedScreen(),
    AppRoutes.profile: (context) => const ProfileScreen(),
    AppRoutes.notifications: (context) => const NotificationScreen(),
  };
}
