import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:3000',
);

const cream = Color(0xFFF8F6F0);
const forest = Color(0xFF304B3B);
const sage = Color(0xFF78917A);
const pale = Color(0xFFE8EDE4);

final appData = AppData();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await appData.load();
  runApp(const RecipeApp());
}

// --------------------------------------------------
// ІНГРЕДІЄНТИ
// --------------------------------------------------

String cleanIngredient(String input) {
  return input
      .trim()
      .replaceFirst(RegExp(r'^[•*\-–]\s*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String ingredientKey(String input) {
  var value = cleanIngredient(input).toLowerCase();

  value = value.replaceAll(
    RegExp(r'\([^)]*\)'),
    '',
  );

  value = value.replaceAll(
    RegExp(r'\d+([.,]\d+)?'),
    '',
  );

  value = value.replaceAll(
    RegExp(
      r'\b(кг|г|гр|мл|л|шт|за смаком|до смаку|за бажанням)\b',
    ),
    '',
  );

  value = value.replaceAll(
    RegExp(r'[^а-яіїєґa-z\s]'),
    '',
  );

  value = value.replaceAll(RegExp(r'\s+'), ' ').trim();

  const aliases = {
    'яйця': 'яйце',
    'яєць': 'яйце',
    'помідори': 'помідор',
    'помідорів': 'помідор',
    'томати': 'помідор',
    'огірки': 'огірок',
    'огірків': 'огірок',
    'яблука': 'яблуко',
    'яблук': 'яблуко',
    'банани': 'банан',
    'бананів': 'банан',
    'картоплі': 'картопля',
    'моркви': 'морква',
    'цибулі': 'цибуля',
    'сиру': 'сир',
    'молока': 'молоко',
    'борошна': 'борошно',
    'цукру': 'цукор',
    'солі': 'сіль',
    'олії': 'олія',
  };

  if (aliases.containsKey(value)) {
    return aliases[value]!;
  }

  for (final entry in aliases.entries) {
    if (value.startsWith('${entry.key} ')) {
      return entry.value;
    }
  }

  return value;
}

List<String> splitIngredients(String raw) {
  return raw
      .split(RegExp(r'\r?\n'))
      .map(cleanIngredient)
      .where((item) => item.isNotEmpty)
      .toList();
}

// --------------------------------------------------
// ЛОКАЛЬНІ ДАНІ
// --------------------------------------------------

class ShoppingItem {
  ShoppingItem(this.name, {this.checked = false});

  String name;
  bool checked;

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'checked': checked,
    };
  }
}

class AppData extends ChangeNotifier {
  final List<ShoppingItem> shopping = [];
  final List<String> pantry = [];
  final Set<int> favorites = {};
  final List<Map<String, dynamic>> myRecipes = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    try {
      final raw = prefs.getString('shopping_items');

      if (raw != null) {
        final decoded = jsonDecode(raw) as List;

        for (final entry in decoded) {
          final item = Map<String, dynamic>.from(entry);

          final name = (item['name'] ?? '').toString();

          if (name.trim().isNotEmpty) {
            shopping.add(
              ShoppingItem(
                name,
                checked: item['checked'] == true,
              ),
            );
          }
        }
      }
    } catch (_) {
      // Якщо старі дані некоректні, залишаємо список порожнім.
    }

    pantry.addAll(
      prefs.getStringList('pantry_items_v1') ?? [],
    );

    for (final value
        in prefs.getStringList('favorites_v1') ?? []) {
      final id = int.tryParse(value);

      if (id != null) {
        favorites.add(id);
      }
    }

    try {
      final raw = prefs.getString('my_recipes_v1');
      if (raw != null) {
        final decoded = jsonDecode(raw) as List;
        myRecipes.addAll(decoded.map((item) => Map<String, dynamic>.from(item)));
      }
    } catch (e) {
      debugPrint('Помилка читання власних рецептів: $e');
    }

    notifyListeners();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(
      'shopping_items',
      jsonEncode(
        shopping.map((item) => item.toJson()).toList(),
      ),
    );

    await prefs.setStringList(
      'pantry_items_v1',
      pantry,
    );

    await prefs.setStringList(
      'favorites_v1',
      favorites.map((id) => id.toString()).toList(),
    );

    await prefs.setString('my_recipes_v1', jsonEncode(myRecipes));
  }

  Future<void> addMyRecipe(Map<String, dynamic> recipe) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = [...myRecipes, recipe];
    final saved = await prefs.setString('my_recipes_v1', jsonEncode(updated));
    if (!saved) throw Exception('Не вдалося записати рецепт.');
    myRecipes.add(recipe);
    notifyListeners();
  }

  void deleteMyRecipe(Map<String, dynamic> recipe) {
    myRecipes.remove(recipe);
    notifyListeners();
    save();
  }

  bool containsShopping(String name) {
    return shopping.any(
      (item) =>
          item.name.toLowerCase() ==
          cleanIngredient(name).toLowerCase(),
    );
  }

  bool addShopping(String name) {
    final value = cleanIngredient(name);

    if (value.isEmpty || containsShopping(value)) {
      return false;
    }

    shopping.add(ShoppingItem(value));
    notifyListeners();
    save();

    return true;
  }

  void removeShopping(ShoppingItem item) {
    shopping.remove(item);
    notifyListeners();
    save();
  }

  void toggleShopping(ShoppingItem item, bool value) {
    item.checked = value;
    notifyListeners();
    save();
  }

  void clearChecked() {
    shopping.removeWhere((item) => item.checked);
    notifyListeners();
    save();
  }

  bool addPantry(String name) {
    final value = cleanIngredient(name);

    if (value.isEmpty) return false;

    if (pantry.any(
      (item) => ingredientKey(item) == ingredientKey(value),
    )) {
      return false;
    }

    pantry.add(value);
    notifyListeners();
    save();

    return true;
  }

  void removePantry(String name) {
    pantry.remove(name);
    notifyListeners();
    save();
  }

  void toggleFavorite(int id) {
    if (!favorites.add(id)) {
      favorites.remove(id);
    }

    notifyListeners();
    save();
  }
}

// --------------------------------------------------
// МОДЕЛЬ РЕЦЕПТА
// --------------------------------------------------

class Recipe {
  final int id;
  final String name;
  final String description;
  final String category;
  final String photo;
  final String ingredients;
  final String instructions;
  final int cookingTime;

  Recipe({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.photo,
    required this.ingredients,
    required this.instructions,
    required this.cookingTime,
  });

  factory Recipe.fromJson(Map<String, dynamic> json) {
    return Recipe(
      id: (json['id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      photo: (json['photo'] ?? '').toString(),
      ingredients: (json['ingredients'] ?? '').toString(),
      instructions: (json['instructions'] ?? '').toString(),
      cookingTime:
          (json['cooking_time'] as num?)?.toInt() ?? 0,
    );
  }

  String get photoUrl {
    if (photo.isEmpty) return '';

    if (photo.startsWith('http')) return photo;

    return '$apiUrl$photo';
  }

  List<String> get ingredientLines {
    return splitIngredients(ingredients);
  }
}

// --------------------------------------------------
// ГОЛОВНИЙ ЗАСТОСУНОК
// --------------------------------------------------

class RecipeApp extends StatelessWidget {
  const RecipeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Моя кулінарна книга',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: cream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: forest,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: cream,
          foregroundColor: forest,
        ),
        cardTheme: const CardThemeData(
          color: Colors.white,
          elevation: 0,
        ),
      ),
      home: const AppShell(),
    );
  }
}

// --------------------------------------------------
// НАВІГАЦІЯ
// --------------------------------------------------

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selectedTab = 0;

  List<Recipe> recipes = [];

  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    fetchRecipes();
  }

  Future<void> fetchRecipes() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      final response = await http
          .get(Uri.parse('$apiUrl/api/recipes'))
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as List;

      if (!mounted) return;

      setState(() {
        recipes = data
            .map(
              (item) => Recipe.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList();

        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error =
            'Не вдалося завантажити рецепти.\n'
            'Перевір, чи працює сервер.\n$e';
        loading = false;
      });
    }
  }

  void navigate(int index) {
    if (index == selectedTab) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      selectedTab = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget page;

    if (loading && selectedTab <= 1) {
      page = const Center(
        child: CircularProgressIndicator(),
      );
    } else if (error != null && selectedTab <= 1) {
      page = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                error!,
                textAlign: TextAlign.center,
              ),
            ),
            FilledButton(
              onPressed: fetchRecipes,
              child: const Text('Спробувати ще раз'),
            ),
          ],
        ),
      );
    } else {
      switch (selectedTab) {
        case 0:
          page = HomeTab(
            recipes: recipes,
            onNavigate: navigate,
            onRefresh: fetchRecipes,
          );
          break;

        case 1:
          page = RecipesTab(recipes: recipes);
          break;

        case 2:
          page = PantryTab(recipes: recipes);
          break;

        case 3:
          page = const ShoppingTab();
          break;

        default:
          page = ProfileTab(
            recipes: recipes,
            onNavigate: navigate,
          );
      }
    }

    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero : const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: child,
          ),
          layoutBuilder: (currentChild, previousChildren) => Stack(
            fit: StackFit.expand,
            children: [
              for (final child in previousChildren)
                IgnorePointer(child: ExcludeSemantics(child: child)),
              ?currentChild,
            ],
          ),
          child: KeyedSubtree(
            key: ValueKey(selectedTab),
            child: page,
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: selectedTab,
        onDestinationSelected: navigate,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Головна',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Рецепти',
          ),
          NavigationDestination(
            icon: Icon(Icons.kitchen_outlined),
            selectedIcon: Icon(Icons.kitchen),
            label: 'Продукти',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket),
            label: 'Покупки',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Профіль',
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// ДОПОМІЖНІ ВІДЖЕТИ
// --------------------------------------------------

class FoodPhoto extends StatelessWidget {
  const FoodPhoto({
    super.key,
    required this.url,
    this.height = 190,
  });

  final String url;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: url.isEmpty
          ? const ColoredBox(
              color: pale,
              child: Icon(
                Icons.restaurant,
                color: sage,
                size: 42,
              ),
            )
          : Image.network(
              url,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded ||
                    MediaQuery.of(context).disableAnimations) {
                  return child;
                }
                return ColoredBox(
                  color: pale,
                  child: AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    child: child,
                  ),
                );
              },
              errorBuilder: (_, error, stackTrace) {
                return const ColoredBox(
                  color: pale,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: sage,
                  ),
                );
              },
            ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Georgia',
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: forest,
        ),
      ),
    );
  }
}

Route<T> smoothRoute<T>({required WidgetBuilder builder}) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.of(context).disableAnimations) return child;
      final curve = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: curve.drive(Tween<Offset>(
            begin: const Offset(0.035, 0.025),
            end: Offset.zero,
          )),
          child: child,
        ),
      );
    },
  );
}

void openRecipe(BuildContext context, Recipe recipe) {
  Navigator.push(
    context,
    smoothRoute(
      builder: (_) => RecipeDetailsPage(recipe: recipe),
    ),
  );
}

void showAdded(
  BuildContext context,
  String name,
  bool added,
) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(milliseconds: 1500),
      behavior: SnackBarBehavior.floating,
      content: Text(
        added
            ? '✓ $name — додано до покупок'
            : '$name уже є у списку',
      ),
    ),
  );
}

// --------------------------------------------------
// ГОЛОВНА СТОРІНКА — КУЛІНАРНИЙ ЖУРНАЛ
// --------------------------------------------------
Recipe? getDailyRecipe(List<Recipe> recipes) {
  if (recipes.isEmpty) return null;

  final now = DateTime.now();

  final dayNumber = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(2026, 1, 1)).inDays;

  final index = dayNumber % recipes.length;

  return recipes[index];
}

class FeaturedCarousel extends StatefulWidget {
  const FeaturedCarousel({super.key, required this.recipes});
  final List<Recipe> recipes;

  @override
  State<FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<FeaturedCarousel> {
  final PageController controller = PageController();
  Timer? timer;
  int active = 0;
  int page = 0;
  bool dragging = false;

  List<({Recipe recipe, String label})> get picks {
    final pool = widget.recipes;
    if (pool.isEmpty) return [];
    final daily = getDailyRecipe(pool)!;
    final remaining = pool.where((r) => r.id != daily.id).toList();
    final result = [(recipe: daily, label: 'РЕЦЕПТ ДНЯ')];
    if (remaining.isEmpty) return result;
    final quick = [...remaining]..sort((a, b) => a.cookingTime.compareTo(b.cookingTime));
    final snack = quick.first;
    result.add((recipe: snack, label: snack.cookingTime <= 20 ? 'ШВИДКИЙ ПЕРЕКУС' : 'СМАЧНА ІДЕЯ'));
    final others = remaining.where((r) => r.id != snack.id).toList();
    if (others.isEmpty) return result;
    final desserts = others.where((r) => r.category.toLowerCase().contains('десерт')).toList();
    final choice = getDailyRecipe(desserts.isEmpty ? others : desserts)!;
    result.add((recipe: choice, label: desserts.isEmpty ? 'НАТХНЕННЯ НА СЬОГОДНІ' : 'ПОТІШ СЕБЕ СМАЧНЕНЬКИМ'));
    return result;
  }

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !controller.hasClients || dragging || picks.length < 2 ||
          !TickerMode.valuesOf(context).enabled || ModalRoute.of(context)?.isCurrent != true ||
          MediaQuery.of(context).disableAnimations) {
        return;
      }
      controller.animateToPage(page + 1,
          duration: const Duration(milliseconds: 400), curve: Curves.easeInOutCubic);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = picks;
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          height: 240,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification && notification.dragDetails != null) dragging = true;
              if (notification is ScrollEndNotification) dragging = false;
              return false;
            },
            child: PageView.builder(
              controller: controller,
              onPageChanged: (index) => setState(() { page = index; active = index % items.length; }),
              itemBuilder: (context, index) {
                final item = items[index % items.length];
                return buildCard(context, item.recipe, item.label);
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(items.length, (index) => AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: active == index ? 20 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: active == index ? forest : sage.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(8),
            ),
          )),
        ),
      ],
    );
  }

  Widget buildCard(BuildContext context, Recipe recipe, String label) {
    return GestureDetector(
              onTap: () => openRecipe(context, recipe),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  children: [
                    FoodPhoto(
                      url: recipe.photoUrl,
                      height: 240,
                    ),

                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(
                                alpha: 0.72,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 18,
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white70,
                              letterSpacing: 2,
                              fontSize: 11,
                            ),
                          ),

                          const SizedBox(height: 5),

                          Text(
                            recipe.name,
                            maxLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Georgia',
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            '${recipe.cookingTime} хв • '
                            'Відкрити рецепт →',
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
  }
}

class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.recipes,
    required this.onNavigate,
    required this.onRefresh,
  });

  final List<Recipe> recipes;
  final ValueChanged<int> onNavigate;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          const Text(
            'THE RECIPE JOURNAL',
            style: TextStyle(
              letterSpacing: 3,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: sage,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Що приготуємо\nсьогодні?',
            style: TextStyle(
              fontFamily: 'Georgia',
              fontSize: 36,
              height: 1.13,
              fontWeight: FontWeight.bold,
              color: forest,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Натхнення для кожного дня — '
            'просто на твоїй кухні.',
            style: TextStyle(
              color: sage,
              fontSize: 14,
            ),
          ),

          const SizedBox(height: 22),

          if (recipes.isNotEmpty)
            FeaturedCarousel(recipes: recipes),

          const SizedBox(height: 26),

          const SectionHeading('Обери свій настрій'),

          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              categoryButton(
                context,
                '🍳 Сніданок',
                'сніданок',
              ),
              categoryButton(
                context,
                '🥗 Обід',
                'обід',
              ),
              categoryButton(
                context,
                '🍲 Вечеря',
                'вечеря',
              ),
              categoryButton(
                context,
                '🍰 Десерти',
                'десерт',
              ),
              categoryButton(
                context,
                '🥤 Напої',
                'напій',
              ),
            ],
          ),

          const SizedBox(height: 24),

          Material(
            color: pale,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onNavigate(2),
              child: const Padding(
                padding: EdgeInsets.all(18),
                child: Row(
                  children: [
                    Icon(
                      Icons.kitchen_outlined,
                      size: 34,
                      color: forest,
                    ),

                    SizedBox(width: 14),

                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Що є в холодильнику?',
                            style: TextStyle(
                              color: forest,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Знайди рецепт із наявних продуктів',
                            style: TextStyle(
                              color: sage,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),

                    Icon(
                      Icons.arrow_forward_ios,
                      size: 16,
                      color: forest,
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 26),

          const SectionHeading('Спробуй сьогодні'),

          ...recipes.take(4).map(
            (recipe) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: CompactRecipeCard(recipe: recipe),
            ),
          ),

          TextButton(
            onPressed: () => onNavigate(1),
            child: const Text(
              'Переглянути всі рецепти →',
            ),
          ),
        ],
      ),
    );
  }

  Widget categoryButton(
    BuildContext context,
    String title,
    String keyword,
  ) {
    return ActionChip(
      label: Text(title),
      backgroundColor: Colors.white,
      side: const BorderSide(color: pale),
      padding: const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: 9,
      ),
      onPressed: () {
        final matching = recipes.where((recipe) {
          return '${recipe.name} ${recipe.category}'
              .toLowerCase()
              .contains(keyword);
        }).toList();

        Navigator.push(
          context,
          smoothRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(title)),
              body: RecipeGrid(
                recipes: matching,
              ),
            ),
          ),
        );
      },
    );
  }
}

// --------------------------------------------------
// КАРТКА РЕЦЕПТА
// --------------------------------------------------

class CompactRecipeCard extends StatelessWidget {
  const CompactRecipeCard({
    super.key,
    required this.recipe,
  });

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => openRecipe(context, recipe),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(15),
              ),
              child: SizedBox(
                width: 105,
                child: FoodPhoto(
                  url: recipe.photoUrl,
                  height: 95,
                ),
              ),
            ),

            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: forest,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      '${recipe.category} • '
                      '${recipe.cookingTime} хв',
                      style: const TextStyle(
                        fontSize: 12,
                        color: sage,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const Icon(
              Icons.chevron_right,
              color: sage,
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// КАТАЛОГ РЕЦЕПТІВ
// --------------------------------------------------

class RecipesTab extends StatefulWidget {
  const RecipesTab({
    super.key,
    required this.recipes,
  });

  final List<Recipe> recipes;

  @override
  State<RecipesTab> createState() => _RecipesTabState();
}

class _RecipesTabState extends State<RecipesTab> {
  String query = '';
  String category = 'Усі';

  @override
  Widget build(BuildContext context) {
    final categories = [
      'Усі',
      ...widget.recipes
          .map((recipe) => recipe.category)
          .where((value) => value.isNotEmpty)
          .toSet(),
    ];

    final found = widget.recipes.where((recipe) {
      final matchesCategory =
          category == 'Усі' ||
          recipe.category == category;

      final matchesSearch =
          '${recipe.name} ${recipe.description}'
              .toLowerCase()
              .contains(query.toLowerCase());

      return matchesCategory && matchesSearch;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            20, 20, 20, 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading('Усі рецепти'),

              TextField(
                onChanged: (value) {
                  setState(() {
                    query = value;
                  });
                },
                decoration: InputDecoration(
                  hintText: 'Пошук рецептів...',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(15),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: categories.map((item) {
                    return Padding(
                      padding:
                          const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: Text(item),
                        selected: category == item,
                        onSelected: (_) {
                          setState(() {
                            category = item;
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),

              const SizedBox(height: 8),

              Text(
                'Знайдено: ${found.length}',
                style: const TextStyle(color: sage),
              ),
            ],
          ),
        ),

        Expanded(
          child: RecipeGrid(recipes: found),
        ),
      ],
    );
  }
}

class RecipeGrid extends StatelessWidget {
  const RecipeGrid({
    super.key,
    required this.recipes,
  });

  final List<Recipe> recipes;

  @override
  Widget build(BuildContext context) {
    if (recipes.isEmpty) {
      return const Center(
        child: Text(
          'Поки немає відповідних рецептів',
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        final columns = width >= 850
            ? 4
            : width >= 550
                ? 3
                : 2;

        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate:
              SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: 245,
          ),
          itemCount: recipes.length,
          itemBuilder: (context, index) {
            final recipe = recipes[index];

            return Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () =>
                    openRecipe(context, recipe),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    FoodPhoto(
                      url: recipe.photoUrl,
                      height: 148,
                    ),

                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.start,
                          children: [
                            Text(
                              recipe.name,
                              maxLines: 2,
                              overflow:
                                  TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: forest,
                              ),
                            ),

                            const Spacer(),

                            Text(
                              '${recipe.category} • '
                              '${recipe.cookingTime} хв',
                              maxLines: 1,
                              overflow:
                                  TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: sage,
                                fontSize: 12,
                              ),
                            ),
                          ],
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

// --------------------------------------------------
// ДЕТАЛЬНА СТОРІНКА РЕЦЕПТА
// --------------------------------------------------

class RecipeDetailsPage extends StatelessWidget {
  const RecipeDetailsPage({
    super.key,
    required this.recipe,
  });

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Рецепт'),
        actions: [
          AnimatedBuilder(
            animation: appData,
            builder: (context, _) {
              final favorite =
                  appData.favorites.contains(recipe.id);

              return IconButton(
                tooltip: 'Улюблені',
                onPressed: () {
                  appData.toggleFavorite(recipe.id);
                },
                icon: AnimatedSwitcher(
                  duration: MediaQuery.of(context).disableAnimations
                      ? Duration.zero : const Duration(milliseconds: 200),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Icon(
                    favorite ? Icons.favorite : Icons.favorite_border,
                    key: ValueKey(favorite),
                    color: favorite ? Colors.redAccent : forest,
                  ),
                ),
              );
            },
          ),
        ],
      ),

      body: ListView(
        children: [
          FoodPhoto(
            url: recipe.photoUrl,
            height: 245,
          ),

          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  recipe.name,
                  style: const TextStyle(
                    fontFamily: 'Georgia',
                    fontSize: 29,
                    fontWeight: FontWeight.bold,
                    color: forest,
                  ),
                ),

                const SizedBox(height: 9),

                Text(
                  '${recipe.category} • '
                  '${recipe.cookingTime} хв',
                  style: const TextStyle(color: sage),
                ),

                if (recipe.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    recipe.description,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.5,
                    ),
                  ),
                ],

                const SizedBox(height: 28),

                const SectionHeading('Інгредієнти'),

                const Text(
                  'Додавай до покупок тільки те, '
                  'що тобі потрібно.',
                  style: TextStyle(
                    color: sage,
                    fontSize: 13,
                  ),
                ),

                const SizedBox(height: 10),

                ...recipe.ingredientLines.map(
                  (ingredient) {
                    return AnimatedBuilder(
                      animation: appData,
                      builder: (context, _) {
                        final already =
                            appData.containsShopping(
                          ingredient,
                        );

                        return Padding(
                          padding:
                              const EdgeInsets.symmetric(
                            vertical: 3,
                          ),
                          child: Material(
                            color: Colors.white,
                            borderRadius:
                                BorderRadius.circular(12),
                            child: ListTile(
                              title: Text(
                                ingredient,
                                style: const TextStyle(
                                  fontSize: 14,
                                ),
                              ),
                              trailing: Icon(
                                already
                                    ? Icons.check_circle
                                    : Icons.add_circle_outline,
                                color: already
                                    ? sage
                                    : forest,
                              ),
                              onTap: () {
                                final added =
                                    appData.addShopping(
                                  ingredient,
                                );

                                showAdded(
                                  context,
                                  ingredient,
                                  added,
                                );
                              },
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),

                const SizedBox(height: 25),

                const SectionHeading(
                  'Спосіб приготування',
                ),

                Text(
                  recipe.instructions,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// ХОЛОДИЛЬНИК
// --------------------------------------------------

class PantryTab extends StatefulWidget {
  const PantryTab({
    super.key,
    required this.recipes,
  });

  final List<Recipe> recipes;

  @override
  State<PantryTab> createState() => _PantryTabState();
}

class _PantryTabState extends State<PantryTab> {
  final controller = TextEditingController();

  bool onlyComplete = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void addProduct() {
    final name = controller.text.trim();

    if (name.isEmpty) return;

    final added = appData.addPantry(name);

    if (added) {
      controller.clear();
    }

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '✓ $name додано до холодильника'
              : 'Цей продукт уже є',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appData,
      builder: (context, _) {
        final available = appData.pantry
            .map(ingredientKey)
            .where((item) => item.isNotEmpty)
            .toSet();

        final results = widget.recipes.map((recipe) {
          final ingredients = recipe.ingredientLines
              .map(ingredientKey)
              .where((item) => item.isNotEmpty)
              .toSet();

          final matched = ingredients
              .where(available.contains)
              .length;

          return (
            recipe: recipe,
            matched: matched,
            total: ingredients.length,
          );
        }).where((item) {
          return item.matched > 0 &&
              (!onlyComplete ||
                  item.matched == item.total);
        }).toList();

        results.sort((a, b) {
          final first =
              a.matched / (a.total == 0 ? 1 : a.total);

          final second =
              b.matched / (b.total == 0 ? 1 : b.total);

          return second.compareTo(first);
        });

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionHeading('Мій холодильник'),

            const Text(
              'Запиши продукти, які є вдома. '
              'Ми підкажемо, що можна приготувати.',
              style: TextStyle(color: sage),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    onSubmitted: (_) => addProduct(),
                    decoration: InputDecoration(
                      hintText: 'Наприклад: яйця',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                IconButton.filled(
                  onPressed: addProduct,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),

            const SizedBox(height: 12),

            if (appData.pantry.isEmpty)
              const Text(
                'Додай перший продукт.',
                style: TextStyle(color: sage),
              ),

            Wrap(
              spacing: 8,
              runSpacing: 5,
              children: appData.pantry.map((product) {
                return InputChip(
                  label: Text(product),
                  onDeleted: () {
                    appData.removePantry(product);
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 24),

            const SectionHeading(
              'Рецепти з твоїх продуктів',
            ),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Тільки ті, для яких усе є',
              ),
              subtitle: const Text(
                'Або показувати рецепти, '
                'де чогось бракує',
              ),
              value: onlyComplete,
              onChanged: (value) {
                setState(() {
                  onlyComplete = value;
                });
              },
            ),

            const SizedBox(height: 8),

            if (results.isEmpty)
              const Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  'Поки збігів немає. '
                  'Спробуй додати ще продукти.',
                  style: TextStyle(color: sage),
                ),
              ),

            ...results.map((result) {
              return Padding(
                padding:
                    const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: Colors.white,
                  borderRadius:
                      BorderRadius.circular(14),
                  child: ListTile(
                    title: Text(
                      result.recipe.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: forest,
                      ),
                    ),
                    subtitle: Text(
                      result.matched == result.total
                          ? '✓ Усі інгредієнти є'
                          : 'Є ${result.matched} із '
                              '${result.total} інгредієнтів',
                    ),
                    trailing:
                        const Icon(Icons.chevron_right),
                    onTap: () {
                      openRecipe(
                        context,
                        result.recipe,
                      );
                    },
                  ),
                ),
              );
            }),

            const SizedBox(height: 12),

            const Text(
              'Пошук поки приблизний. '
              'Для точніших результатів потрібно '
              'впорядкувати назви інгредієнтів.',
              style: TextStyle(
                fontSize: 12,
                color: sage,
              ),
            ),
          ],
        );
      },
    );
  }
}

// --------------------------------------------------
// СПИСОК ПОКУПОК
// --------------------------------------------------

class ShoppingTab extends StatefulWidget {
  const ShoppingTab({super.key});

  @override
  State<ShoppingTab> createState() => _ShoppingTabState();
}

class _ShoppingTabState extends State<ShoppingTab> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void addProduct() {
    final value = controller.text.trim();

    if (value.isEmpty) return;

    final added = appData.addShopping(value);

    if (added) {
      controller.clear();
    }

    showAdded(context, value, added);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appData,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionHeading('Список покупок'),

            const Text(
              'Тут тільки ті продукти, '
              'які ти сама обрала.',
              style: TextStyle(color: sage),
            ),

            const SizedBox(height: 18),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    onSubmitted: (_) => addProduct(),
                    decoration: InputDecoration(
                      hintText: 'Додати продукт вручну',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                IconButton.filled(
                  onPressed: addProduct,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),

            const SizedBox(height: 14),

            if (appData.shopping.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                  child: Text(
                    'Список поки порожній 🛒\n'
                    'Відкрий рецепт і додай '
                    'потрібні інгредієнти.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),

            ...appData.shopping.map((item) {
              return Card(
                child: CheckboxListTile(
                  value: item.checked,
                  onChanged: (value) {
                    appData.toggleShopping(
                      item,
                      value ?? false,
                    );
                  },
                  title: Text(
                    item.name,
                    style: TextStyle(
                      decoration: item.checked
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  secondary: IconButton(
                    tooltip: 'Видалити',
                    icon: const Icon(
                      Icons.delete_outline,
                    ),
                    onPressed: () {
                      appData.removeShopping(item);
                    },
                  ),
                ),
              );
            }),

            if (appData.shopping.any(
              (item) => item.checked,
            ))
              TextButton.icon(
                onPressed: appData.clearChecked,
                icon: const Icon(
                  Icons.cleaning_services_outlined,
                ),
                label: const Text(
                  'Прибрати куплене',
                ),
              ),
          ],
        );
      },
    );
  }
}

// --------------------------------------------------
// ОСОБИСТИЙ КАБІНЕТ БЕЗ РЕЄСТРАЦІЇ
// --------------------------------------------------

class ProfileTab extends StatelessWidget {
  const ProfileTab({
    super.key,
    required this.recipes,
    required this.onNavigate,
  });

  final List<Recipe> recipes;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appData,
      builder: (context, _) {
        final favorites = recipes.where((recipe) {
          return appData.favorites.contains(recipe.id);
        }).toList();

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionHeading('Мій простір'),

            const CircleAvatar(
              radius: 34,
              backgroundColor: pale,
              child: Icon(
                Icons.person_outline,
                size: 38,
                color: forest,
              ),
            ),

            const SizedBox(height: 10),

            const Center(
              child: Text(
                'Моя кулінарна книга',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: forest,
                ),
              ),
            ),

            const Center(
              child: Text(
                'Без реєстрації • '
                'дані на цьому пристрої',
                style: TextStyle(
                  color: sage,
                  fontSize: 12,
                ),
              ),
            ),

            const SizedBox(height: 28),

            ListTile(
              leading: const Icon(
                Icons.favorite_outline,
                color: forest,
              ),
              title: const Text(
                'Улюблені рецепти',
              ),
              subtitle: Text(
                'Збережено: ${favorites.length}',
              ),
            ),

            if (favorites.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Натисни сердечко в рецепті, '
                  'щоб зберегти його.',
                  style: TextStyle(color: sage),
                ),
              ),

            ...favorites.map(
              (recipe) => Padding(
                padding:
                    const EdgeInsets.only(bottom: 10),
                child: CompactRecipeCard(
                  recipe: recipe,
                ),
              ),
            ),

            const Divider(height: 30),

            ListTile(
              leading: const Icon(Icons.edit_note, color: forest),
              title: const Text('Мої рецепти'),
              subtitle: Text('Створено: ${appData.myRecipes.length}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                smoothRoute(builder: (_) => const MyRecipesPage()),
              ),
            ),

            ListTile(
              leading:
                  const Icon(Icons.kitchen_outlined),
              title: const Text('Мої продукти'),
              subtitle: Text(
                '${appData.pantry.length} у холодильнику',
              ),
              trailing:
                  const Icon(Icons.chevron_right),
              onTap: () => onNavigate(2),
            ),

            ListTile(
              leading: const Icon(
                Icons.shopping_basket_outlined,
              ),
              title: const Text('Мої покупки'),
              subtitle: Text(
                '${appData.shopping.length} у списку',
              ),
              trailing:
                  const Icon(Icons.chevron_right),
              onTap: () => onNavigate(3),
            ),

            const Divider(height: 30),

            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Про застосунок'),
              subtitle: Text(
                'Рецепти надходять із REST API. '
                'Особисті списки зберігаються локально.',
              ),
            ),
          ],
        );
      },
    );
  }
}
// --------------------------------------------------
// ВЛАСНІ РЕЦЕПТИ (ЗБЕРІГАЮТЬСЯ НА ПРИСТРОЇ)
// --------------------------------------------------

// Displays locally saved photos on Android/iOS and Base64 photos on web.
Widget savedRecipePhoto(String photo, {double? height, double? width}) {
  Widget fallback() => ColoredBox(
    color: pale,
    child: Icon(Icons.broken_image_outlined, color: sage),
  );
  if (photo.startsWith('base64:')) {
    try {
      return Image.memory(
        base64Decode(photo.substring(7)),
        height: height, width: width, fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      );
    } catch (_) {
      return fallback();
    }
  }
  if (kIsWeb) return fallback();
  return Image.file(
    File(photo), height: height, width: width, fit: BoxFit.cover,
    errorBuilder: (_, _, _) => fallback(),
  );
}

class MyRecipesPage extends StatelessWidget {
  const MyRecipesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Мої рецепти')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          smoothRoute(builder: (_) => const AddMyRecipePage()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Новий рецепт'),
      ),
      body: AnimatedBuilder(
        animation: appData,
        builder: (context, _) {
          if (appData.myRecipes.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Тут будуть твої рецепти.\nНатисни «Новий рецепт», щоб створити перший.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: sage, fontSize: 16),
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            itemCount: appData.myRecipes.length,
            itemBuilder: (context, index) {
              final recipe = appData.myRecipes[index];
              return Card(
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 55,
                      height: 55,
                      child: (recipe['photo'] ?? '').toString().isNotEmpty
                          ? savedRecipePhoto(recipe['photo'].toString())
                          : const ColoredBox(
                              color: pale,
                              child: Icon(Icons.restaurant_menu, color: forest),
                            ),
                    ),
                  ),
                  title: Text(
                    recipe['name'].toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    "${recipe['category']} • ${recipe['cooking_time']} хв",
                  ),
                  onTap: () => Navigator.push(
                    context,
                    smoothRoute(
                      builder: (_) => MyRecipeDetailsPage(recipe: recipe),
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Видалити',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('Видалити рецепт?'),
                          content: const Text('Цю дію неможливо скасувати.'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext, false),
                              child: const Text('Скасувати'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext, true),
                              child: const Text('Видалити'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) appData.deleteMyRecipe(recipe);
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class AddMyRecipePage extends StatefulWidget {
  const AddMyRecipePage({super.key});

  @override
  State<AddMyRecipePage> createState() => _AddMyRecipePageState();
}

class _AddMyRecipePageState extends State<AddMyRecipePage> {
  XFile? selectedPhoto;
  Uint8List? selectedPhotoBytes;
  final ImagePicker picker = ImagePicker();
  bool saving = false;

  Future<void> pickPhoto() async {
    try {
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: kIsWeb ? 65 : 80,
        maxWidth: kIsWeb ? 1000 : 1400,
      );
      if (image == null || !mounted) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      if (kIsWeb && bytes.length > 600 * 1024) {
        throw Exception('Обери фото розміром до 600 КБ після стиснення.');
      }
      setState(() {
        selectedPhoto = image;
        selectedPhotoBytes = bytes;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не вдалося вибрати фото: $error')),
      );
    }
  }

  Future<String> savePhoto() async {
    if (selectedPhoto == null) return '';
    if (kIsWeb) return 'base64:${base64Encode(selectedPhotoBytes!)}';
    final directory = await getApplicationDocumentsDirectory();
    final extension = selectedPhoto!.path.toLowerCase().endsWith('.png')
        ? '.png' : '.jpg';
    final filename = 'recipe_${DateTime.now().microsecondsSinceEpoch}$extension';
    final file = await File(selectedPhoto!.path).copy(
      '${directory.path}${Platform.pathSeparator}$filename',
    );
    return file.path;
  }

  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController();
  final timeController = TextEditingController();
  final descriptionController = TextEditingController();
  final ingredientsController = TextEditingController();
  final instructionsController = TextEditingController();

  String category = 'Сніданок';
  static const categories = [
    'Сніданок', 'Обід', 'Вечеря', 'Десерт', 'Напій', 'Салат', 'Інше',
  ];

  @override
  void dispose() {
    nameController.dispose();
    timeController.dispose();
    descriptionController.dispose();
    ingredientsController.dispose();
    instructionsController.dispose();
    super.dispose();
  }

  Widget field(
    TextEditingController controller,
    String label, {
    String? hint,
    int lines = 1,
    bool requiredField = false,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        maxLines: lines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          alignLabelWithHint: lines > 1,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
        validator: (value) => requiredField && (value == null || value.trim().isEmpty)
            ? 'Заповни це поле'
            : null,
      ),
    );
  }

  Future<void> saveRecipe() async {
    if (saving || !formKey.currentState!.validate()) return;
    final time = int.tryParse(timeController.text.trim());
    if (time == null || time <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Вкажи правильний час приготування')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      final photoPath = await savePhoto();
      if (!mounted) return;
      await appData.addMyRecipe({
        'name': nameController.text.trim(),
        'category': category,
        'cooking_time': time,
        'description': descriptionController.text.trim(),
        'ingredients': ingredientsController.text.trim(),
        'instructions': instructionsController.text.trim(),
        'photo': photoPath,
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(content: Text('✓ Рецепт збережено!')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не вдалося зберегти рецепт: $error')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новий рецепт')),
      body: Form(
        key: formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionHeading('Створи свій рецепт'),
            const Text(
              'Запиши улюблену страву, щоб вона завжди була під рукою.',
              style: TextStyle(color: sage),
            ),
            const SizedBox(height: 24),
            GestureDetector(
              onTap: pickPhoto,
              child: Container(
                height: 190,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: pale,
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: selectedPhoto == null
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined,
                              size: 48, color: forest),
                          SizedBox(height: 10),
                          Text('Додати фотографію',
                              style: TextStyle(color: forest,
                                  fontWeight: FontWeight.bold)),
                          Text('Обрати з галереї',
                              style: TextStyle(color: sage)),
                        ],
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(selectedPhotoBytes!, fit: BoxFit.cover),
                          const Positioned(
                            right: 8,
                            bottom: 8,
                            child: Chip(
                              avatar: Icon(Icons.edit, size: 16),
                              label: Text('Змінити фото'),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            field(nameController, 'Назва страви' , hint: 'Наприклад: Сирники', requiredField: true),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: InputDecoration(
                labelText: 'Категорія',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              items: categories.map((item) => DropdownMenuItem(
                value: item, child: Text(item),
              )).toList(),
              onChanged: (value) {
                if (value != null) setState(() => category = value);
              },
            ),
            const SizedBox(height: 16),
            field(timeController, 'Час приготування (хв)',
                hint: 'Наприклад: 30', keyboardType: TextInputType.number,
                requiredField: true),
            field(descriptionController, 'Опис страви', lines: 3),
            field(ingredientsController, 'Інгредієнти',
                hint: 'Сир — 300 г\nЯйце — 1 шт\nБорошно — 3 ст. л.',
                lines: 6, requiredField: true),
            field(instructionsController, 'Спосіб приготування',
                hint: '1. Змішати інгредієнти...\n2. Сформувати сирники...',
                lines: 7, requiredField: true),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: saving ? null : saveRecipe,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Зберегти рецепт'),
              style: FilledButton.styleFrom(
                backgroundColor: forest,
                padding: const EdgeInsets.all(17),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

class MyRecipeDetailsPage extends StatelessWidget {
  const MyRecipeDetailsPage({super.key, required this.recipe});

  final Map<String, dynamic> recipe;

  @override
  Widget build(BuildContext context) {
    final ingredients = splitIngredients(recipe['ingredients'].toString());
    return Scaffold(
      appBar: AppBar(title: const Text('Мій рецепт')),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          if ((recipe['photo'] ?? '').toString().isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: savedRecipePhoto(
                recipe['photo'].toString(),
                height: 240,
                width: double.infinity,
              ),
            )
          else
            const Icon(Icons.restaurant_menu, size: 70, color: sage),
          const SizedBox(height: 16),
          Text(
            recipe['name'].toString(),
            style: const TextStyle(
              fontFamily: 'Georgia', fontSize: 30,
              fontWeight: FontWeight.bold, color: forest,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "${recipe['category']} • ${recipe['cooking_time']} хв",
            style: const TextStyle(color: sage),
          ),
          const SizedBox(height: 20),
          if (recipe['description'].toString().isNotEmpty)
            Text(recipe['description'].toString(),
                style: const TextStyle(fontSize: 16, height: 1.5)),
          const SizedBox(height: 25),
          const SectionHeading('Інгредієнти'),
          const Text('Натисни на продукт, щоб додати його до покупок.',
              style: TextStyle(color: sage)),
          const SizedBox(height: 10),
          ...ingredients.map((ingredient) => AnimatedBuilder(
            animation: appData,
            builder: (context, _) {
              final already = appData.containsShopping(ingredient);
              return Card(
                child: ListTile(
                  title: Text(ingredient),
                  trailing: Icon(
                    already ? Icons.check_circle : Icons.add_circle_outline,
                    color: sage,
                  ),
                  onTap: () {
                    final added = appData.addShopping(ingredient);
                    showAdded(context, ingredient, added);
                  },
                ),
              );
            },
          )),
          const SizedBox(height: 25),
          const SectionHeading('Спосіб приготування'),
          Text(recipe['instructions'].toString(),
              style: const TextStyle(fontSize: 16, height: 1.7)),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
