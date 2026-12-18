import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/widgets/auth_wrapper.dart';
import '../features/auth/providers/auth_provider.dart';
import '../features/appointments/providers/appointment_provider.dart';
import '../features/home/screens/public_profile_screen.dart';
import '../features/articles/screens/public_article_screen.dart';
import '../features/articles/screens/article_details_screen.dart';
import '../features/articles/services/pb_article_service.dart';
import '../features/appointments/services/pb_appointment_service.dart';
import '../features/appointments/widgets/sheets/appointment_details_sheet.dart';
import '../features/notifications/providers/notification_provider.dart';
import '../models/notification.dart';
import '../features/game/widgets/nerve_game_sheet.dart';

class AppRouter {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  
  static const String root = '/';
  static const String main = '/main';
  
  // قائمة المسارات المحجوزة التي لا يجب اعتبارها أسماء مستخدمين
  static const List<String> reservedRoutes = [
    root,
    main,
    '/login',
    '/register',
    '/settings',
    '/search',
    '/notifications',
    '/index.html',
    '/home',
    '/app',
    '/ar',
    '/en',
  ];

  static final RegExp _pbIdRegex = RegExp(r'^[a-zA-Z0-9]{15}$');

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    final name = settings.name;
    if (name == null || name.isEmpty) return null;

    // 0. معالجة روابط الدعوات (/join أو /invite)
    String? token;
    if (name.startsWith('/join') || name.startsWith('/invite')) {
      final uri = Uri.parse(name);
      token = uri.queryParameters['token'];
    } else if (kIsWeb) {
      final baseUri = Uri.base;
      if (baseUri.path.startsWith('/join') || baseUri.path.startsWith('/invite')) {
        token = baseUri.queryParameters['token'];
      }
    }
    if (token != null && token.isNotEmpty) {
      return MaterialPageRoute(
        settings: settings,
        builder: (context) => InviteLinkHandler(token: token!),
      );
    }

    // 1. معالجة المسارات المحجوزة والجذرية بأمان (حتى لو كانت مع query params مثل ?fbclid=...)
    final cleanPath = name.split('?').first.replaceAll(RegExp(r'^/|/$'), '');
    final lowerCleanPath = cleanPath.toLowerCase();
    if (cleanPath.isEmpty ||
        reservedRoutes.contains(name) ||
        reservedRoutes.contains('/$lowerCleanPath')) {
      if (name == root || name == main) {
        return null; // سيستخدم MaterialApp جدول الـ routes/home العادي
      }
      return MaterialPageRoute(
        settings: settings,
        builder: (context) => const AuthWrapper(),
      );
    }

    // 2. معالجة المسار القديم /profile/username (للتوافق)
    if (name.startsWith('/profile/')) {
      final usernameOrId = cleanPath.replaceFirst('profile/', '').split('/').first;
      if (usernameOrId.isNotEmpty) {
        return MaterialPageRoute(
          settings: settings,
          builder: (context) => PublicProfileScreen(usernameOrId: usernameOrId),
        );
      }
    }

    // 3. Catch-all: أي مسار آخر يعتبر إما اسم مستخدم أو مسار لمقال صالح
    if (cleanPath.contains('/')) {
      final parts = cleanPath.split('/').where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) {
        final username = parts[0];
        final secondPart = parts[1];

        if (secondPart.toLowerCase() == 'articles' || secondPart.toLowerCase() == 'art') {
          return MaterialPageRoute(
            settings: settings,
            builder: (context) => PublicProfileScreen(
              usernameOrId: username,
              initialTabIndex: 1,
            ),
          );
        }

        // لا نفتح شاشة المقال إلا إذا كان المعرّف بصيغة PocketBase الحقيقية (15 حرفاً/رقماً)
        if (_pbIdRegex.hasMatch(secondPart)) {
          return MaterialPageRoute(
            settings: settings,
            builder: (context) => PublicArticleScreen(
              username: username,
              articleId: secondPart,
            ),
          );
        }

        // أي مسار فرعي غير صالح يعيد الزائر بأمان لشاشة التطبيق/الدخول بدلاً من شاشة خطأ المقال
        return MaterialPageRoute(
          settings: settings,
          builder: (context) => const AuthWrapper(),
        );
      }
    }

    // مسار اسم مستخدم فقط (مثل hussain) - نتجنب أسماء الملفات مثل .html/.js/.png
    if (cleanPath.contains('.html') || cleanPath.contains('.js') || cleanPath.contains('.css')) {
      return MaterialPageRoute(
        settings: settings,
        builder: (context) => const AuthWrapper(),
      );
    }

    return MaterialPageRoute(
      settings: settings,
      builder: (context) => PublicProfileScreen(usernameOrId: cleanPath),
    );
  }

  /// معالجة نقر الإشعار وتوجيه المستخدم للمكان الصحيح
  static void handleNotificationTap(NotificationModel notification) async {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    
    // 1. تعليم الإشعار كمقروء
    try {
      Provider.of<NotificationProvider>(context, listen: false).markAsRead(notification.id);
    } catch (_) {}

    final relatedId = notification.relatedId;
    if (relatedId.isEmpty) return;

    // 2. توجيه المستخدم حسب نوع الإشعار
    if (notification.type == NotificationType.follow || notification.type == NotificationType.approvalRequest) {
      // التوجيه لملف الشخص الذي تابعني
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PublicProfileScreen(usernameOrId: relatedId),
        ),
      );
    } else if (notification.type == NotificationType.invite || 
               notification.type == NotificationType.cancel || 
               notification.type == NotificationType.reminder) {
      // جلب الموعد وفتح تفاصيله
      try {
        final apptService = PbAppointmentService();
        final appointment = await apptService.getAppointmentById(relatedId);
        if (context.mounted) {
          showModalBottomSheet(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (context) => AppointmentDetailsSheet(appointment: appointment),
          );
        }
      } catch (e) {
        print('⚠️ Failed to open appointment details: $e');
      }
    } else if (notification.type == NotificationType.visit || notification.type == NotificationType.system) {
      if (relatedId == 'game_nerve') {
        NerveGameSheet.show(context);
        return;
      }
      // إذا كان زيارة ملف شخصي لعضو مسجل
      final isProfileVisit = notification.message.contains('ملف');
      
      if (isProfileVisit && relatedId.length == 15) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PublicProfileScreen(usernameOrId: relatedId),
          ),
        );
      } else if (relatedId.length == 15) {
        try {
          final articleService = PbArticleService();
          final article = await articleService.getArticleById(relatedId);
          if (context.mounted) {
            final isComment = notification.title.contains('تعليق') || notification.message.contains('علق');
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ArticleDetailsScreen(
                  article: article,
                  openComments: isComment,
                ),
              ),
            );
          }
        } catch (e) {
          print('⚠️ Failed to open article details: $e');
        }
      }
    }
  }
}

class InviteLinkHandler extends StatefulWidget {
  final String token;
  const InviteLinkHandler({super.key, required this.token});

  @override
  State<InviteLinkHandler> createState() => _InviteLinkHandlerState();
}

class _InviteLinkHandlerState extends State<InviteLinkHandler> {
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleToken());
  }

  Future<void> _handleToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pending_invite_token', widget.token);

    if (mounted) {
      final auth = Provider.of<AuthProvider>(context, listen: false);
      if (auth.isAuthenticated) {
        // حذف التوكن من الذاكرة قبل التنشيط لمنع أي استدعاء مزدوج
        await prefs.remove('pending_invite_token');
        final apptProvider = Provider.of<AppointmentProvider>(context, listen: false);
        final success = await apptProvider.claimAppointmentByToken(widget.token);
        if (success && mounted) {
          auth.setJustClaimedInvitation(true);
          Navigator.pushReplacementNamed(context, '/main');
          return;
        }
      }
      setState(() {
        _initialized = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
    return const AuthWrapper();
  }
}