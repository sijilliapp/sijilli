import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:sijilli/core/extensions/context_l10n.dart';
import '../../../models/article.dart';
import '../../../models/user.dart';
import '../services/pb_article_service.dart';
import '../../settings/services/pb_user_service.dart';
import '../widgets/article_content_renderer.dart';
import '../widgets/comment_section.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimens.dart';
import '../../../core/services/pocketbase_client.dart';
import '../../home/screens/public_profile_screen.dart';
import 'package:provider/provider.dart';
import '../providers/article_provider.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../../core/utils/app_date_formatter.dart';
import '../../../core/utils/web_utils.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/widgets/loaders/loading_screen.dart';
import 'package:sijilli/features/articles/widgets/tag_chip.dart';
import '../widgets/collapsible_content.dart';
import 'package:sijilli/core/utils/image_saver_util.dart';
import '../../../core/utils/article_printer.dart';
import '../../../core/utils/audio_helper.dart';
import '../../../core/local/local_db_service.dart';

class PublicArticleScreen extends StatefulWidget {
  final String username;
  final String articleId;

  const PublicArticleScreen({
    super.key,
    required this.username,
    required this.articleId,
  });

  @override
  State<PublicArticleScreen> createState() => _PublicArticleScreenState();
}

class _PublicArticleScreenState extends State<PublicArticleScreen> {
  final _articleService = PbArticleService();
  final _userService = PbUserService();
  
  Article? _article;
  UserModel? _authorProfile;
  bool _isLoading = true;
  String? _error;
  bool _isDefinitiveNotFound = false;
  // 0 = مطوية (بنر)، 1 = كاملة بزوايا، 2 = ملء شاشة dialog
  int _coverState = 0;

  String? _activeStreamingAudioUrl;
  int _streamingStartIndex = -1;
  int _lastStreamingInsertedLength = 0;

  int _findTagInsertionIndex(String rawText, String cleanName) {
    final lines = rawText.split('\n');
    int tagLineIndex = -1;
    
    for (int i = 0; i < lines.length; i++) {
      final lineUpper = lines[i].toUpperCase().trim();
      if (lineUpper.startsWith('[AUDIO_ADVANCED') && lineUpper.toLowerCase().contains(cleanName)) {
        tagLineIndex = i;
        break;
      }
    }
    
    if (tagLineIndex == -1) {
      for (int i = 0; i < lines.length; i++) {
        final lineUpper = lines[i].toUpperCase().trim();
        if (lineUpper == '[AUDIO_ADVANCED]') {
          tagLineIndex = i;
          break;
        }
      }
    }
    
    if (tagLineIndex != -1) {
      int offset = 0;
      for (int i = 0; i <= tagLineIndex; i++) {
        offset += lines[i].length + 1;
      }
      return offset - 1;
    }
    
    return -1;
  }

  void _handleReadModeAITextGenerated(String generatedText, String audioUrl, bool isFinal) async {
    final rawText = _article!.text;
    final originalName = audioUrl.split('/').last;
    final cleanName = AudioHelper.getCleanAudioTitle(originalName).toLowerCase();

    // 1. Initialize active streaming session if needed
    if (_activeStreamingAudioUrl != audioUrl) {
      final int tagOffset = _findTagInsertionIndex(rawText, cleanName);
      
      if (tagOffset != -1) {
        _streamingStartIndex = tagOffset;
      } else {
        _streamingStartIndex = rawText.length;
      }
      
      _activeStreamingAudioUrl = audioUrl;
      _lastStreamingInsertedLength = 0;
    }

    // 2. Perform in-place range replacement
    final String replacement = '\n$generatedText\n';
    final String updatedText = rawText.replaceRange(
      _streamingStartIndex,
      _streamingStartIndex + _lastStreamingInsertedLength,
      replacement,
    );
    
    _lastStreamingInsertedLength = replacement.length;

    // Update state locally so it renders immediately
    setState(() {
      _article = _article!.copyWith(text: updatedText);
    });

    // 3. Save to database if it's the final completed string
    if (isFinal) {
      _activeStreamingAudioUrl = null;
      _streamingStartIndex = -1;
      _lastStreamingInsertedLength = 0;

      try {
        await _articleService.updateArticle(
          id: _article!.id,
          text: updatedText,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تفريغ وحفظ النص الصوتي في المقال بنجاح')),
        );
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل حفظ التفريغ في الخادم: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  void _showCommentsSheet() {
    if (_article == null) return;
    
    // أخذ القارئ المجهول لصفحة الدخول
    final currentUserId = PocketBaseClient.instance.pb.authStore.record?.id;
    if (currentUserId == null) {
      Navigator.of(context).pushReplacementNamed('/main');
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CommentSection(article: _article!),
    );
  }

  @override
  void initState() {
    super.initState();
    _fetchArticle();
  }

  Future<void> _fetchArticle() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _isDefinitiveNotFound = false;
    });

    Article fetchedArticle;
    try {
      final article = await _articleService.getArticleById(widget.articleId);

      // التأكد أن المقال منشور فعلاً
      if (!article.isPublished) {
        if (mounted) {
          setState(() {
            _isDefinitiveNotFound = true;
            _error = context.l10n.errorArticleNotPublished;
            _isLoading = false;
          });
        }
        removeWebLoader();
        return;
      }

      fetchedArticle = article;
    } catch (e) {
      // محاولة التحميل من قاعدة البيانات المحلية في حال عدم وجود اتصال بالإنترنت
      try {
        final cached = await LocalDbService.instance.getArticles();
        final localArticle = cached.firstWhere((a) => a.id == widget.articleId);
        if (mounted) {
          setState(() {
            _article = localArticle;
            _authorProfile = localArticle.author;
            _isLoading = false;
            _error = null;
            _isDefinitiveNotFound = false;
          });
        }
        removeWebLoader();
        return;
      } catch (_) {}

      final isNotFound = e is ClientException && (e.statusCode == 404 || e.statusCode == 403);
      if (mounted) {
        setState(() {
          _isDefinitiveNotFound = isNotFound;
          _error = context.l10n.errorFetchingArticle;
          _isLoading = false;
        });
      }
      removeWebLoader();
      return;
    }

    // نعرض المقال فوراً قبل أي عمليات جانبية كي لا يُسقط أي خطأ ثانوي عرض المقال
    if (mounted) {
      setState(() {
        _article = fetchedArticle.copyWith(viewsCount: fetchedArticle.viewsCount + 1);
        _authorProfile = fetchedArticle.author;
        _isLoading = false;
        _error = null;
        _isDefinitiveNotFound = false;
      });
    }
    removeWebLoader();

    // العمليات الجانبية معزولة تماماً عن حالة عرض المقال
    if (mounted) {
      try {
        Provider.of<ArticleProvider>(context, listen: false)
            .fetchComments(fetchedArticle.id)
            .catchError((_) {});
      } catch (_) {}
    }

    _fetchAuthorProfile(widget.username, fetchedArticle.authorId);

    if (mounted) {
      try {
        Provider.of<ArticleProvider>(context, listen: false)
            .incrementViews(fetchedArticle.id, article: fetchedArticle);
      } catch (e) {
        print('⚠️ Failed to increment views from PublicArticleScreen: $e');
      }
    }

    if (mounted) {
      final currentUserId = PocketBaseClient.instance.pb.authStore.record?.id;
      if (currentUserId == null || currentUserId != fetchedArticle.authorId) {
        try {
          Provider.of<ArticleProvider>(context, listen: false).trackArticleVisit(
            articleId: fetchedArticle.id,
            authorId: fetchedArticle.authorId,
            articleTitle: fetchedArticle.title,
          );
        } catch (e) {
          print('⚠️ Failed to call trackArticleVisit from PublicArticleScreen: $e');
        }
      }
    }

    // حفظ النسخة محلياً في الـ Cache لتمكين قراءتها لاحقاً دون إنترنت
    try {
      final cachedList = await LocalDbService.instance.getArticles();
      final idx = cachedList.indexWhere((a) => a.id == fetchedArticle.id);
      if (idx != -1) {
        cachedList[idx] = fetchedArticle;
      } else {
        cachedList.add(fetchedArticle);
      }
      await LocalDbService.instance.saveArticles(cachedList);
    } catch (e) {
      print('⚠️ Failed to save public article to local DB: $e');
    }
  }

  /// جلب بيانات المؤلف بشكل مستقل في الخلفية مع إعادة المحاولة عند الفشل.
  /// يُحدِّث الـ state بمجرد وصول البيانات، دون التأثير على عرض المقال.
  Future<void> _fetchAuthorProfile(String username, String authorId) async {
    int retries = 0;
    const maxRetries = 4;
    const retryDelay = Duration(milliseconds: 2000);

    while (retries <= maxRetries) {
      try {
        // نحاول أولاً بالـ username، وإذا فشل نحاول بالـ authorId
        UserModel? fetched = await _userService.getPublicProfile(username);
        fetched ??= await _userService.getPublicProfile(authorId);

        if (fetched != null && mounted) {
          setState(() {
            _authorProfile = fetched;
          });
        }
        return;
      } catch (e) {
        retries++;
        if (retries <= maxRetries) {
          print('🔄 [PublicArticleScreen] Retrying author fetch (attempt $retries/$maxRetries): $e');
          await Future.delayed(retryDelay);
        } else {
          print('❌ [PublicArticleScreen] Failed to fetch author after $maxRetries retries: $e');
        }
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final themeProvider = Provider.of<ThemeProvider>(context);
    final fontFamily = settingsProvider.articleFontFamily;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 500),
      transitionBuilder: (Widget child, Animation<double> animation) {
        return FadeTransition(opacity: animation, child: child);
      },
      child: _isLoading
          ? Scaffold(
              key: const ValueKey('loading'),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                leading: const BackButton(color: AppColors.primary),
              ),
              body: const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          : Scaffold(
              key: const ValueKey('content'),
              appBar: AppBar(
                title: _article == null
                    ? Text(context.l10n.article, style: const TextStyle(fontWeight: FontWeight.bold))
                    : const SizedBox.shrink(),
                centerTitle: false,
                actions: _article == null
                    ? null
                    : [
                        IconButton(
                          tooltip: context.l10n.readingFontTooltip,
                          icon: Icon(
                            Icons.font_download,
                            color: fontFamily != 'Default' ? AppColors.primary : null,
                          ),
                          onPressed: () {
                            showModalBottomSheet(
                              context: context,
                              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                              ),
                              builder: (context) {
                                return SafeArea(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox(height: 16),
                                      Container(
                                        width: 40,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: Colors.grey.withOpacity(0.3),
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        context.l10n.readingFontTooltip,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      const Divider(),
                                      Flexible(
                                        child: ListView(
                                          shrinkWrap: true,
                                          children: [
                                            ...themeProvider.availableFonts.map((font) {
                                              final isSelected = fontFamily == font;
                                              return ListTile(
                                                title: Text(
                                                  font == 'Default' ? context.l10n.defaultFontStyle : font,
                                                  style: ThemeProvider.getTextStyleForFont(
                                                    font,
                                                    TextStyle(
                                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                      color: isSelected ? AppColors.primary : null,
                                                    ),
                                                  ),
                                                ),
                                                trailing: isSelected 
                                                    ? const Icon(Icons.check_circle, color: AppColors.primary)
                                                    : null,
                                                onTap: () async {
                                                  await settingsProvider.setArticleFontFamily(font);
                                                  if (context.mounted) {
                                                    Navigator.pop(context);
                                                  }
                                                },
                                              );
                                            }).toList(),
                                            const Divider(),
                                            ListenableBuilder(
                                              listenable: settingsProvider,
                                              builder: (context, _) => SwitchListTile(
                                                title: const Text(
                                                  'ضبط أسطر الفقرات تلقائياً',
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                subtitle: const Text(
                                                  'توزيع الكلمات بالتساوي لمحاذاة النص من الجانبين ومنع الفراغات الزائدة',
                                                  style: TextStyle(fontSize: 12),
                                                ),
                                                value: settingsProvider.justifyArticles,
                                                activeColor: AppColors.primary,
                                                onChanged: (val) async {
                                                  await settingsProvider.setJustifyArticles(val);
                                                },
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            textDirection: TextDirection.ltr,
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundImage: _authorProfile?.getAvatarUrl(PocketBaseClient.instance.pb.baseURL) != null
                                    ? NetworkImage(_authorProfile!.getAvatarUrl(PocketBaseClient.instance.pb.baseURL)!)
                                    : null,
                                child: _authorProfile?.getAvatarUrl(PocketBaseClient.instance.pb.baseURL) == null
                                    ? const Icon(Icons.person, size: 18)
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _authorProfile?.name ?? widget.username,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    '@${widget.username}',
                                    style: TextStyle(
                                      color: AppColors.getHintColor(context),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
              ),
              body: _buildBody(fontFamily),
            ),
    );
  }

  Widget _buildBody(String? fontFamily) {
    final currentUserId = PocketBaseClient.instance.pb.authStore.record?.id;
    final bool isAuthor = _article != null && currentUserId != null && currentUserId == _article!.authorId;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null || _article == null) {
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: AppColors.getCardBackground(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.getBorder(context).withValues(alpha: 0.5),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isDefinitiveNotFound ? Icons.info_outline : Icons.cloud_off_rounded,
                  size: 48,
                  color: _isDefinitiveNotFound ? AppColors.alert : AppColors.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  _isDefinitiveNotFound
                      ? (isAr ? 'لم يعد هذا المقال متاحاً..' : 'This article is no longer available.')
                      : (isAr
                          ? 'تعذر الاتصال بالخادم حالياً، قد يكون الخادم في وضع الاستيقاظ.'
                          : 'Could not reach the server right now. Please try again.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                if (!_isDefinitiveNotFound) ...[
                  ElevatedButton.icon(
                    onPressed: _fetchArticle,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      isAr ? 'إعادة المحاولة' : 'Retry',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PublicProfileScreen(usernameOrId: widget.username),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    child: Text(
                      isAr ? 'قم بالاطلاع على مقالات الكاتب المنشورة' : "View author's published articles",
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pushNamedAndRemoveUntil('/main', (route) => false);
                  },
                  child: Text(
                    isAr ? 'الانتقال إلى سجلي' : 'Go to Sijilli',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final hasImage = _article!.image != null && _article!.image!.isNotEmpty;
    final List<String> audioUrls = _article!.audioFiles
        .map((file) => 'https://sijilli.pockethost.io/api/files/articles/${_article!.id}/$file')
        .toList();
    final List<String> imageUrls = _article!.imageFiles
        .map((file) => 'https://sijilli.pockethost.io/api/files/articles/${_article!.id}/$file')
        .toList();
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isDesktop = screenWidth > 800;

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // اللمحة الزمنية
        Row(
          children: [
            Text(
              AppDateFormatter.formatArticleDateTime(_article!.createdAt, context.l10n.localeName),
              style: TextStyle(
                fontSize: 12,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
  
        // غلاف المقال
        if (hasImage) ...[
          AnimatedSize(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: GestureDetector(
              onTap: () {
                if (_coverState == 0) {
                  setState(() => _coverState = 1);
                } else if (_coverState == 1) {
                  final imageUrl = 'https://sijilli.pockethost.io/api/files/articles/${_article!.id}/${_article!.image}';
                  FullScreenImageViewer.show(context, imageUrl);
                }
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  'https://sijilli.pockethost.io/api/files/articles/${_article!.id}/${_article!.image}',
                  width: double.infinity,
                  height: _coverState == 0 ? 120.0 : null,
                  fit: _coverState == 0 ? BoxFit.cover : BoxFit.fitWidth,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
  
        // محتوى المقال
        CollapsibleContent(
          buttonText: context.l10n.fullArticle,
          onExpand: hasImage
              ? () => setState(() => _coverState = 1)
              : null,
          child: ArticleContentRenderer(
            text: _article!.text,
            fontFamily: fontFamily,
            audioUrls: audioUrls,
            imageFiles: imageUrls,
            articleId: _article!.id,
            audioMetadata: _article!.audioMetadata,
            onTextGenerated: isAuthor ? _handleReadModeAITextGenerated : null,
            onTextUpdated: isAuthor ? (updatedText) async {
              setState(() {
                _article = _article!.copyWith(text: updatedText);
              });
              try {
                await _articleService.updateArticle(
                  id: _article!.id,
                  text: updatedText,
                );
              } catch (e) {
                debugPrint('Error updating article text in public screen: $e');
              }
            } : null,
            onMetadataUpdated: isAuthor ? (updatedMetadata) async {
              setState(() {
                _article = _article!.copyWith(audioMetadata: updatedMetadata);
              });
              try {
                await _articleService.updateArticle(
                  id: _article!.id,
                  audioMetadata: updatedMetadata,
                );
              } catch (e) {
                debugPrint('Error updating article metadata in public screen: $e');
              }
            } : null,
          ),
        ),
        
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (_article!.tags.isNotEmpty)
              Expanded(
                child: Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: _article!.tags.map((tag) => TagChip(tag: tag)).toList(),
                ),
              )
            else
              const Spacer(),
            const SizedBox(width: 16),
            GestureDetector(
              onTap: () {
                if (_article != null) {
                  _showPrintOptionsSheet(context, _article!);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.grey.withOpacity(0.35),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.print_outlined,
                      size: 13,
                      color: Colors.grey.shade700,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'طباعة (A4)',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        // شريط التفاعل (الإعجاب والتعليقات)
        const Divider(),
        Consumer<ArticleProvider>(
          builder: (context, provider, child) {
            final currentUserId = PocketBaseClient.instance.pb.authStore.record?.id;
            
            // البحث عن نسخة المقال المحدثة في المزود
            final innerArticle = provider.articles.firstWhere(
              (a) => a.id == _article!.id, 
              orElse: () => _article!,
            );
            
            final commentsCount = provider.getCommentsForArticle(innerArticle.id).length;
            
            return Row(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Icon(
                    Icons.visibility_outlined,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                Text(
                  '${innerArticle.viewsCount}',
                  style: TextStyle(
                    fontSize: AppDimens.textSizeM,
                    fontWeight: FontWeight.bold,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: _showCommentsSheet,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
                    child: Text(
                      context.l10n.commentsCount(commentsCount),
                      style: TextStyle(
                        fontSize: AppDimens.textSizeM,
                        fontWeight: FontWeight.bold,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.comment_outlined, color: AppColors.getTextSecondary(context)),
                  onPressed: _showCommentsSheet,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 30),
        
        // زر العودة أو الدخول
        Center(
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pushReplacementNamed('/main'),
            child: Text(context.l10n.browseApp),
          ),
        ),
        const SizedBox(height: 40),
      ],
    );

    if (isDesktop) {
      content = Container(
        margin: const EdgeInsets.symmetric(vertical: 32.0),
        padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 32.0),
        decoration: BoxDecoration(
          color: AppColors.getCardBackground(context),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
          border: Border.all(
            color: AppColors.getBorder(context).withOpacity(0.5),
            width: 1,
          ),
        ),
        child: content,
      );
    }

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? (screenWidth - 720) / 2 : 16.0,
          vertical: 16.0,
        ),
        child: content,
      ),
    );
  }

  void _showPrintOptionsSheet(BuildContext context, Article article) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        bool useTwoColumns = false;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'خيارات الطباعة',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).textTheme.titleLarge?.color,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).dividerColor.withOpacity(0.1),
                        ),
                      ),
                      child: Column(
                        children: [
                          RadioListTile<bool>(
                            value: false,
                            groupValue: useTwoColumns,
                            activeColor: AppColors.primary,
                            title: const Text(
                              'عمود واحد (افتراضي)',
                              style: TextStyle(fontSize: 14),
                            ),
                            subtitle: const Text(
                              'طباعة المقال في عمود واحد كامل الصفحة',
                              style: TextStyle(fontSize: 12),
                            ),
                            onChanged: (val) {
                              if (val != null) setSheetState(() => useTwoColumns = val);
                            },
                          ),
                          const Divider(height: 1),
                          RadioListTile<bool>(
                            value: true,
                            groupValue: useTwoColumns,
                            activeColor: AppColors.primary,
                            title: const Text(
                              'عمودان (تنسيق صحيفة)',
                              style: TextStyle(fontSize: 14),
                            ),
                            subtitle: const Text(
                              'تقسيم المقال لعمودين متوازيين لتوفير الورق وتسهيل القراءة',
                              style: TextStyle(fontSize: 12),
                            ),
                            onChanged: (val) {
                              if (val != null) setSheetState(() => useTwoColumns = val);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(context);
                        try {
                          await ArticlePrinter.printArticle(context, article, useTwoColumns: useTwoColumns);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('حدث خطأ أثناء محاولة الطباعة: $e'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'بدء الطباعة',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
