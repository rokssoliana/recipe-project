
const express = require('express');
const cors = require('cors');
const multer = require('multer');
const Database = require('better-sqlite3');
const path = require('path');
const fs = require('fs');

const app = express();
const PORT = 3000;

// Папка для фотографій рецептів
const uploadsDir = path.join(__dirname, 'uploads');

if (!fs.existsSync(uploadsDir)) {
  fs.mkdirSync(uploadsDir);
}

app.use(cors());
app.use(express.json());
app.use('/uploads', express.static(uploadsDir));
app.use(express.static(path.join(__dirname, 'public')));

app.get('/admin', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'admin.html'));
});

// Підключення бази даних
const db = new Database(path.join(__dirname, 'recipes.db'));

db.pragma('foreign_keys = ON');

db.exec(`
  CREATE TABLE IF NOT EXISTS recipes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    description TEXT DEFAULT '',
    cooking_time INTEGER NOT NULL,
    category TEXT NOT NULL,
    photo TEXT DEFAULT '',
    ingredients TEXT NOT NULL,
    instructions TEXT NOT NULL,
    created_at TEXT DEFAULT CURRENT_TIMESTAMP
  );
`);

// Налаштування завантаження фотографій
const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, uploadsDir);
  },
  filename: (req, file, cb) => {
    const extension = path.extname(file.originalname).toLowerCase();
    const safeExtension = /^\.[a-z0-9]{1,8}$/.test(extension)
      ? extension
      : '.jpg';

    cb(null, `${Date.now()}-${Math.round(Math.random() * 1e9)}${safeExtension}`);
  }
});

const upload = multer({
  storage,
  limits: { fileSize: 5 * 1024 * 1024 },
  fileFilter: (req, file, cb) => {
    if (file.mimetype.startsWith('image/')) {
      cb(null, true);
    } else {
      cb(new Error('Можна завантажувати лише зображення.'));
    }
  }
});

// Перевірка роботи сервера
app.get('/', (req, res) => {
  res.json({ message: 'Recipe API працює!' });
});

// Отримання всіх рецептів
app.get('/api/recipes', (req, res) => {
  const recipes = db.prepare(
    'SELECT * FROM recipes ORDER BY id DESC'
  ).all();

  res.json(recipes);
});
// Масовий імпорт рецептів
app.post('/api/recipes/import', (req, res) => {
  const recipes = req.body.recipes;

  if (!Array.isArray(recipes) || recipes.length === 0) {
    return res.status(400).json({
      error: 'Не передано список рецептів.'
    });
  }

  // Перевіряємо всі рецепти перед імпортом
  const preparedRecipes = [];

  for (const recipe of recipes) {
    const {
      name,
      description = '',
      cooking_time,
      category,
      photo = '',
      ingredients,
      instructions
    } = recipe;

    const time = Number(cooking_time);

    const ingredientsText = Array.isArray(ingredients)
      ? ingredients.join('\n')
      : ingredients;

    const instructionsText = Array.isArray(instructions)
      ? instructions.join('\n')
      : instructions;

    if (
      typeof name !== 'string' ||
      !name.trim() ||
      !Number.isInteger(time) ||
      time <= 0 ||
      typeof category !== 'string' ||
      !category.trim() ||
      typeof ingredientsText !== 'string' ||
      !ingredientsText.trim() ||
      typeof instructionsText !== 'string' ||
      !instructionsText.trim() ||
      typeof photo !== 'string'
    ) {
      return res.status(400).json({
        error: `Перевір дані рецепта: ${name || 'без назви'}.`
      });
    }

    if (photo && !/^https?:\/\/\S+$/i.test(photo)) {
      return res.status(400).json({
        error: `Некоректне посилання на фото рецепта "${name}".`
      });
    }

    preparedRecipes.push({
      name: name.trim(),
      description: String(description).trim(),
      cooking_time: time,
      category: category.trim(),
      photo: photo.trim(),
      ingredients: ingredientsText.trim(),
      instructions: instructionsText.trim()
    });
  }

  try {
    const insertRecipe = db.prepare(`
      INSERT INTO recipes
        (name, description, cooking_time, category, photo, ingredients, instructions)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    `);

    const findRecipe = db.prepare(`
      SELECT id FROM recipes
      WHERE LOWER(TRIM(name)) = LOWER(TRIM(?))
    `);

    const importRecipes = db.transaction((items) => {
      let added = 0;
      let skipped = 0;

      for (const recipe of items) {
        // Не додаємо рецепт, якщо така назва вже є
        if (findRecipe.get(recipe.name)) {
          skipped++;
          continue;
        }

        insertRecipe.run(
          recipe.name,
          recipe.description,
          recipe.cooking_time,
          recipe.category,
          recipe.photo,
          recipe.ingredients,
          recipe.instructions
        );

        added++;
      }

      return { added, skipped };
    });

    const result = importRecipes(preparedRecipes);

    res.status(201).json({
      message: 'Імпорт завершено!',
      added: result.added,
      skipped: result.skipped
    });

  } catch (error) {
    console.error(error);

    res.status(500).json({
      error: 'Не вдалося імпортувати рецепти.'
    });
  }
});

// Отримання одного рецепта
app.get('/api/recipes/:id', (req, res) => {
  const recipe = db.prepare(
    'SELECT * FROM recipes WHERE id = ?'
  ).get(req.params.id);

  if (!recipe) {
    return res.status(404).json({ error: 'Рецепт не знайдено.' });
  }

  res.json(recipe);
});

// Додавання рецепта з фотографією
app.post('/api/recipes', upload.single('photo'), (req, res) => {
  const {
    name,
    description = '',
    cooking_time,
    category,
    ingredients,
    instructions
  } = req.body;

  const time = Number(cooking_time);

  if (
    !name?.trim() ||
    !Number.isInteger(time) ||
    time <= 0 ||
    !category?.trim() ||
    !ingredients?.trim() ||
    !instructions?.trim()
  ) {
    if (req.file) fs.unlinkSync(req.file.path);

    return res.status(400).json({
      error: 'Заповни назву, час, категорію, інгредієнти та кроки приготування.'
    });
  }

  const photo = req.file ? `/uploads/${req.file.filename}` : '';

  try {
    const result = db.prepare(`
      INSERT INTO recipes
        (name, description, cooking_time, category, photo, ingredients, instructions)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    `).run(
      name.trim(),
      description.trim(),
      time,
      category.trim(),
      photo,
      ingredients.trim(),
      instructions.trim()
    );

    const recipe = db.prepare(
      'SELECT * FROM recipes WHERE id = ?'
    ).get(result.lastInsertRowid);

    res.status(201).json({
      message: 'Рецепт успішно додано!',
      recipe
    });
  } catch (error) {
    if (req.file) fs.unlinkSync(req.file.path);
    console.error(error);
    res.status(500).json({ error: 'Не вдалося зберегти рецепт.' });
  }
});

app.patch("/api/recipes/:id/photo", upload.single("photo"), (req, res) => {
  const recipeId = req.params.id;

  if (!req.file) {
    return res.status(400).json({
      message: "Оберіть фотографію"
    });
  }

  const recipe = db.prepare(
    "SELECT id FROM recipes WHERE id = ?"
  ).get(recipeId);

  if (!recipe) {
    return res.status(404).json({
      message: "Рецепт не знайдено"
    });
  }

  const photoPath = `/uploads/${req.file.filename}`;

  db.prepare(
    "UPDATE recipes SET photo = ? WHERE id = ?"
  ).run(photoPath, recipeId);

  res.json({
    message: "Фотографію успішно оновлено",
    photo: photoPath
  });
});

// Оновлення фотографії рецепта
app.patch("/api/recipes/:id/photo", upload.single("photo"), (req, res) => {
  const recipeId = req.params.id;

  if (!req.file) {
    return res.status(400).json({
      message: "Оберіть фотографію"
    });
  }

  const recipe = db.prepare(
    "SELECT id FROM recipes WHERE id = ?"
  ).get(recipeId);

  if (!recipe) {
    return res.status(404).json({
      message: "Рецепт не знайдено"
    });
  }

  const photoPath = `/uploads/${req.file.filename}`;

  db.prepare(
    "UPDATE recipes SET photo = ? WHERE id = ?"
  ).run(photoPath, recipeId);

  res.json({
    message: "Фотографію успішно оновлено",
    photo: photoPath
  });
});

// Обробка помилок завантаження
app.use((err, req, res, next) => {
  if (err instanceof multer.MulterError) {
    const message = err.code === 'LIMIT_FILE_SIZE'
      ? 'Фото має бути не більшим за 5 МБ.'
      : 'Помилка завантаження фотографії.';

    return res.status(400).json({ error: message });
  }

  if (err) {
    return res.status(400).json({ error: err.message });
  }

  next();
});

app.listen(PORT, () => {
  console.log(`Recipe API запущено: http://localhost:${PORT}`);
});
