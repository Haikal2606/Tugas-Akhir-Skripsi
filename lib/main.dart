import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:math';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const NutriGuideApp());
}

// ============================================
// GLOBAL FAVORIT NOTIFIER
// ============================================
final ValueNotifier<List<FoodItem>> favoritNotifier =
ValueNotifier<List<FoodItem>>([]);

// ============================================
// MODEL CLASSES
// ============================================

class UserData {
  final int age;
  final String gender;
  final double weight;
  final double height;
  final String activity;

  UserData({
    required this.age,
    required this.gender,
    required this.weight,
    required this.height,
    required this.activity,
  });

  Map<String, dynamic> toMap() {
    return {
      'age': age,
      'gender': gender,
      'weight': weight,
      'height': height,
      'activity': activity,
    };
  }
}

class NutritionResult {
  final double bbi;
  final double bmr;
  final double tdee;
  final double dailyCalories;
  final double dailyProtein;

  NutritionResult({
    required this.bbi,
    required this.bmr,
    required this.tdee,
    required this.dailyCalories,
    required this.dailyProtein,
  });
}

class FoodItem {
  final String id;
  final String name;
  final String category;
  final double calories;
  final double protein;
  final String? imageUrl;
  final String? description;
  final double? carbs;
  final double? fat;
  final double? fiber;

  FoodItem({
    required this.id,
    required this.name,
    required this.category,
    required this.calories,
    required this.protein,
    this.imageUrl,
    this.description,
    this.carbs,
    this.fat,
    this.fiber,
  });

  factory FoodItem.fromFirestore(DocumentSnapshot doc) {
    Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
    return FoodItem(
      id: doc.id,
      name: data['nama_makanan'] ?? '',
      category: data['kategori'] ?? '',
      calories: (data['kalori'] ?? 0).toDouble(),
      protein: (data['protein'] ?? 0).toDouble(),
      imageUrl: data['imageUrl'],
      description: data['description'],
      carbs: data['karbohidrat']?.toDouble(),
      fat: data['lemak']?.toDouble(),
      fiber: data['serat']?.toDouble(),
    );
  }
}

// ============================================
// NUTRITION CALCULATOR
// ============================================

class NutritionCalculator {
  static double calculateBBI(double height) {
    return (height - 100) - (0.1 * (height - 100));
  }

  static double calculateBMR(
      String gender, double weight, double height, int age) {
    if (gender.toLowerCase() == 'male' || gender.toLowerCase() == 'laki-laki') {
      return 88.362 + (13.397 * weight) + (4.799 * height) - (5.677 * age);
    } else {
      return 447.593 + (9.247 * weight) + (3.098 * height) - (4.330 * age);
    }
  }

  static double calculateTDEE(double bmr, String activity) {
    double activityFactor;
    if (activity.toLowerCase() == 'athlete' ||
        activity.toLowerCase() == 'atlet') {
      activityFactor = 1.8;
    } else {
      activityFactor = 1.5;
    }
    return bmr * activityFactor;
  }

  static double calculateDailyProtein(double weight, String activity) {
    double proteinPerKg;
    if (activity.toLowerCase() == 'athlete' ||
        activity.toLowerCase() == 'atlet') {
      proteinPerKg = 1.8;
    } else {
      proteinPerKg = 1.0;
    }
    return weight * proteinPerKg;
  }

  static NutritionResult calculateNutrition(UserData userData) {
    double bbi = calculateBBI(userData.height);
    double bmr = calculateBMR(
        userData.gender, userData.weight, userData.height, userData.age);
    double tdee = calculateTDEE(bmr, userData.activity);
    double dailyCalories = tdee;
    double dailyProtein =
    calculateDailyProtein(userData.weight, userData.activity);

    return NutritionResult(
      bbi: bbi,
      bmr: bmr,
      tdee: tdee,
      dailyCalories: dailyCalories,
      dailyProtein: dailyProtein,
    );
  }
}

// ============================================
// FIREBASE SERVICE
// ============================================

class FirebaseService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> saveUserData(
      String userId, UserData userData, NutritionResult result) async {
    try {
      await _firestore.collection('users').doc(userId).set({
        ...userData.toMap(),
        'kalori_harian': result.dailyCalories,
        'protein_harian': result.dailyProtein,
        'bmr': result.bmr,
        'tdee': result.tdee,
        'bbi': result.bbi,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      print('Error saving user data: $e');
      rethrow;
    }
  }

  Future<List<FoodItem>> getFoodRecommendations(
      double targetCalories, double targetProtein) async {
    try {
      QuerySnapshot snapshot = await _firestore.collection('foods').get();

      List<FoodItem> allFoods =
      snapshot.docs.map((doc) => FoodItem.fromFirestore(doc)).toList();

      List<FoodItem> recommendedFoods = allFoods.where((food) {
        return food.calories > 0 && food.protein > 0;
      }).toList();

      recommendedFoods.sort((a, b) {
        double scoreA = _calculateMatchScore(a, targetCalories, targetProtein);
        double scoreB = _calculateMatchScore(b, targetCalories, targetProtein);
        return scoreB.compareTo(scoreA);
      });

      return recommendedFoods;
    } catch (e) {
      print('Error getting food recommendations: $e');
      return [];
    }
  }

  double _calculateMatchScore(
      FoodItem food, double targetCalories, double targetProtein) {
    double targetCalPerMeal = targetCalories / 3;
    double targetProtPerMeal = targetProtein / 3;

    double calDiff = (food.calories - targetCalPerMeal).abs();
    double protDiff = (food.protein - targetProtPerMeal).abs();

    double calScore = max(0, 100 - (calDiff / targetCalPerMeal * 100));
    double protScore = max(0, 100 - (protDiff / targetProtPerMeal * 100));

    return (calScore + protScore) / 2;
  }

  Future<List<FoodItem>> getFoodsByMealTime(
      String mealTime, double targetCalories, double targetProtein) async {
    try {
      double minCal, maxCal;
      switch (mealTime.toLowerCase()) {
        case 'sarapan':
          minCal = targetCalories * 0.20;
          maxCal = targetCalories * 0.30;
          break;
        case 'makan siang':
          minCal = targetCalories * 0.30;
          maxCal = targetCalories * 0.35;
          break;
        case 'makan malam':
          minCal = targetCalories * 0.25;
          maxCal = targetCalories * 0.30;
          break;
        default:
          minCal = 0;
          maxCal = targetCalories;
      }

      QuerySnapshot snapshot = await _firestore
          .collection('foods')
          .where('kategori', isEqualTo: mealTime)
          .get();

      List<FoodItem> foods = snapshot.docs
          .map((doc) => FoodItem.fromFirestore(doc))
          .where((food) => food.calories >= minCal && food.calories <= maxCal)
          .toList();

      foods.sort((a, b) {
        double scoreA = _calculateMatchScore(a, targetCalories, targetProtein);
        double scoreB = _calculateMatchScore(b, targetCalories, targetProtein);
        return scoreB.compareTo(scoreA);
      });

      return foods.take(5).toList();
    } catch (e) {
      print('Error getting foods by meal time: $e');
      return [];
    }
  }
}

// ============================================
// ROOT APP WIDGET
// ============================================
class NutriGuideApp extends StatelessWidget {
  const NutriGuideApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NutriGuide',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.green,
        scaffoldBackgroundColor: Colors.grey[50],
        appBarTheme: const AppBarTheme(
          elevation: 0,
          centerTitle: true,
        ),
      ),
      home: const SplashScreen(),
    );
  }
}

// ============================================
// SPLASH SCREEN
// ============================================
class SplashScreen extends StatelessWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF66BB6A), Color(0xFF43A047), Color(0xFF2E7D32)],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 20,
                      spreadRadius: 5,
                    ),
                  ],
                ),
                child: const Icon(Icons.apple,
                    size: 80, color: Color(0xFF43A047)),
              ),
              const SizedBox(height: 32),
              const Text(
                'NutriGuide',
                style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: Colors.white),
              ),
              const SizedBox(height: 8),
              const Text(
                'Rekomendasi Makanan Sehat Personal',
                style: TextStyle(fontSize: 16, color: Colors.white),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 48),
              ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const InputScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF43A047),
                  padding:
                  const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30)),
                  elevation: 8,
                ),
                child: const Text('Mulai',
                    style:
                    TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================
// INPUT SCREEN - FORM DATA PERSONAL
// ============================================
class InputScreen extends StatefulWidget {
  const InputScreen({Key? key}) : super(key: key);

  @override
  State<InputScreen> createState() => _InputScreenState();
}

class _InputScreenState extends State<InputScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _ageCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  String? _gender;
  String? _activity;

  String? _ageError;
  String? _genderError;
  String? _weightError;
  String? _heightError;
  String? _activityError;

  String? _validateAge(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Usia wajib diisi';
    }
    final age = int.tryParse(value);
    if (age == null) {
      return 'Usia harus berupa angka';
    }
    if (age < 15 || age > 100) {
      return 'Usia harus antara 15-100 tahun';
    }
    return null;
  }

  String? _validateWeight(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Berat badan wajib diisi';
    }
    final weight = double.tryParse(value);
    if (weight == null) {
      return 'Berat badan harus berupa angka';
    }
    if (weight <= 0) {
      return 'Berat badan harus lebih besar dari 0';
    }
    if (weight < 30 || weight > 300) {
      return 'Berat badan harus antara 30-300 kg';
    }
    return null;
  }

  String? _validateHeight(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Tinggi badan wajib diisi';
    }
    final height = double.tryParse(value);
    if (height == null) {
      return 'Tinggi badan harus berupa angka';
    }
    if (height <= 0) {
      return 'Tinggi badan harus lebih besar dari 0';
    }
    if (height < 100 || height > 250) {
      return 'Tinggi badan harus antara 100-250 cm';
    }
    return null;
  }

  String? _validateGender() {
    if (_gender == null) {
      return 'Jenis kelamin wajib dipilih';
    }
    return null;
  }

  String? _validateActivity() {
    if (_activity == null) {
      return 'Tingkat aktivitas fisik wajib dipilih';
    }
    return null;
  }

  bool _validateAllFields() {
    setState(() {
      _ageError = _validateAge(_ageCtrl.text);
      _genderError = _validateGender();
      _weightError = _validateWeight(_weightCtrl.text);
      _heightError = _validateHeight(_heightCtrl.text);
      _activityError = _validateActivity();
    });

    return _ageError == null &&
        _genderError == null &&
        _weightError == null &&
        _heightError == null &&
        _activityError == null;
  }

  void _handleSubmit() {
    if (_validateAllFields()) {
      UserData userData = UserData(
        age: int.parse(_ageCtrl.text),
        gender: _gender!,
        weight: double.parse(_weightCtrl.text),
        height: double.parse(_heightCtrl.text),
        activity: _activity!,
      );

      NutritionResult result = NutritionCalculator.calculateNutrition(userData);

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ResultScreen(
            userData: userData,
            result: result,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mohon lengkapi semua data dengan benar'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  bool _isValid() =>
      _ageCtrl.text.isNotEmpty &&
          _weightCtrl.text.isNotEmpty &&
          _heightCtrl.text.isNotEmpty &&
          _gender != null &&
          _activity != null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [Color(0xFF43A047), Color(0xFF66BB6A)]),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('Data Personal',
                        style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                    SizedBox(height: 8),
                    Text('Masukkan data Anda untuk perhitungan kebutuhan gizi',
                        style: TextStyle(fontSize: 14, color: Colors.white70)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    _buildInputCard('Usia (tahun)', _ageCtrl, 'Contoh: 25',
                        _ageError, () {
                          setState(() {
                            _ageError = _validateAge(_ageCtrl.text);
                          });
                        }),
                    const SizedBox(height: 16),
                    _buildGenderCard(),
                    const SizedBox(height: 16),
                    _buildInputCard('Berat Badan (kg)', _weightCtrl,
                        'Contoh: 65', _weightError, () {
                          setState(() {
                            _weightError = _validateWeight(_weightCtrl.text);
                          });
                        }),
                    const SizedBox(height: 16),
                    _buildInputCard('Tinggi Badan (cm)', _heightCtrl,
                        'Contoh: 170', _heightError, () {
                          setState(() {
                            _heightError = _validateHeight(_heightCtrl.text);
                          });
                        }),
                    const SizedBox(height: 16),
                    _buildActivityCard(),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isValid() ? _handleSubmit : null,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: Colors.green,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          elevation: 4,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Text('Hitung Kebutuhan Gizi',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white)),
                            SizedBox(width: 8),
                            Icon(
                              Icons.arrow_forward,
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputCard(String title, TextEditingController ctrl, String hint,
      String? error, VoidCallback onChanged) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            TextFormField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                hintText: hint,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                  BorderSide(color: error != null ? Colors.red : Colors.grey),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                      color: error != null ? Colors.red : Colors.grey[300]!),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                      color: error != null ? Colors.red : Colors.green, width: 2),
                ),
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                errorStyle: const TextStyle(height: 0),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16, color: Colors.red),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        error,
                        style: const TextStyle(fontSize: 12, color: Colors.red),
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

  Widget _buildGenderCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: _genderError != null ? Colors.red : Colors.transparent),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Jenis Kelamin',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _genderBtn('Laki-laki', 'male', Icons.male)),
                const SizedBox(width: 12),
                Expanded(
                    child: _genderBtn('Perempuan', 'female', Icons.female)),
              ],
            ),
            if (_genderError != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16, color: Colors.red),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _genderError!,
                        style: const TextStyle(fontSize: 12, color: Colors.red),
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

  Widget _genderBtn(String label, String val, IconData icon) {
    bool sel = _gender == val;
    return InkWell(
      onTap: () => setState(() {
        _gender = val;
        _genderError = null;
      }),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
              color: sel ? Colors.green : Colors.grey[300]!, width: 2),
          borderRadius: BorderRadius.circular(8),
          color: sel ? Colors.green[50] : Colors.white,
        ),
        child: Column(
          children: [
            Icon(icon, size: 32, color: sel ? Colors.green : Colors.grey),
            const SizedBox(height: 8),
            Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: sel ? Colors.green : Colors.grey[700])),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: _activityError != null ? Colors.red : Colors.transparent),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tingkat Aktivitas Fisik',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            _activityBtn('Non-Atlet', 'Aktivitas fisik ringan-sedang', 'non',
                Icons.directions_walk),
            const SizedBox(height: 12),
            _activityBtn('Atlet', 'Latihan intensif & terstruktur', 'athlete',
                Icons.fitness_center),
            if (_activityError != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16, color: Colors.red),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _activityError!,
                        style: const TextStyle(fontSize: 12, color: Colors.red),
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

  Widget _activityBtn(
      String title, String sub, String val, IconData icon) {
    bool sel = _activity == val;
    return InkWell(
      onTap: () => setState(() {
        _activity = val;
        _activityError = null;
      }),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
              color: sel ? Colors.green : Colors.grey[300]!, width: 2),
          borderRadius: BorderRadius.circular(8),
          color: sel ? Colors.green[50] : Colors.white,
        ),
        child: Row(
          children: [
            Icon(icon, size: 28, color: sel ? Colors.green : Colors.grey),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: sel ? Colors.green : Colors.black87)),
                  const SizedBox(height: 4),
                  Text(sub,
                      style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================
// RESULT SCREEN - HASIL PERHITUNGAN
// ============================================
class ResultScreen extends StatelessWidget {
  final UserData userData;
  final NutritionResult result;

  const ResultScreen({
    Key? key,
    required this.userData,
    required this.result,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF43A047), Color(0xFF66BB6A)],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: const Icon(
                          Icons.arrow_back,
                          color: Color(0xFF43A047),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 16),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Hasil Perhitungan',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Kebutuhan gizi harian Anda',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  _card(
                      'Berat Badan Ideal',
                      '${result.bbi.toStringAsFixed(1)} kg',
                      'BBI menggunakan Formula Broca',
                      Icons.monitor_weight,
                      Colors.teal),
                  const SizedBox(height: 16),
                  _card(
                      'Basal Metabolic Rate',
                      '${result.bmr.toStringAsFixed(0)} kkal',
                      'Energi minimal untuk fungsi tubuh dasar',
                      Icons.calculate,
                      Colors.blue),
                  const SizedBox(height: 16),
                  _card(
                      'Total Daily Energy Expenditure',
                      '${result.tdee.toStringAsFixed(0)} kkal',
                      'Total energi yang dibutuhkan per hari',
                      Icons.fitness_center,
                      Colors.purple),
                  const SizedBox(height: 16),
                  _gradCard(
                      'Kebutuhan Kalori Harian',
                      '${result.dailyCalories.toStringAsFixed(0)} kkal',
                      'Kalori untuk maintenance berat badan',
                      Icons.restaurant,
                      [Color(0xFFFF9800), Color(0xFFFF6F00)],
                      true,
                      result.dailyCalories / 2500),
                  const SizedBox(height: 16),
                  _gradCard(
                      'Kebutuhan Protein Harian',
                      '${result.dailyProtein.toStringAsFixed(1)} gram',
                      _getProteinDescription(userData.activity),
                      Icons.apple,
                      [Color(0xFF66BB6A), Color(0xFF43A047)],
                      false,
                      0),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (c) => RecommendationScreen(
                                targetCalories: result.dailyCalories,
                                targetProtein: result.dailyProtein,
                              ))),
                      style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: Colors.green,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          elevation: 4),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Text('Lihat Rekomendasi Makanan',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white)),
                            SizedBox(width: 8),
                            Icon(
                              Icons.arrow_forward,
                              color: Colors.white,
                            )
                          ]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _getProteinDescription(String activity) {
    if (activity.toLowerCase() == 'athlete' ||
        activity.toLowerCase() == 'atlet') {
      return '1.8 gram per kg berat badan (Atlet)';
    } else {
      return '1.0 gram per kg berat badan (Non-Atlet)';
    }
  }

  Widget _card(
      String title, String val, String sub, IconData icon, Color col) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: col.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: col, size: 28)),
                const SizedBox(width: 16),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: TextStyle(
                                  fontSize: 13, color: Colors.grey[600])),
                          const SizedBox(height: 4),
                          Text(val,
                              style: const TextStyle(
                                  fontSize: 24, fontWeight: FontWeight.bold))
                        ])),
              ],
            ),
            const SizedBox(height: 12),
            Text(sub,
                style: TextStyle(fontSize: 13, color: Colors.grey[600])),
          ],
        ),
      ),
    );
  }

  Widget _gradCard(String title, String val, String sub, IconData icon,
      List<Color> cols, bool prog, double progressValue) {
    return Container(
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: cols),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
                color: cols[0].withOpacity(0.3),
                blurRadius: 8,
                offset: const Offset(0, 4))
          ]),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: Colors.white, size: 28)),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 14)),
                        const SizedBox(height: 4),
                        Text(val,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 32,
                                fontWeight: FontWeight.bold))
                      ])),
            ],
          ),
          if (prog) ...[
            const SizedBox(height: 16),
            ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                    value: progressValue,
                    minHeight: 8,
                    backgroundColor: Colors.white.withOpacity(0.3),
                    valueColor:
                    const AlwaysStoppedAnimation(Colors.white)))
          ],
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(sub,
                style: const TextStyle(color: Colors.white70, fontSize: 13))
          ],
        ],
      ),
    );
  }
}

// ============================================
// RECOMMENDATION SCREEN - ROOT WIDGET DENGAN BOTTOM NAV
// ============================================
class RecommendationScreen extends StatefulWidget {
  final double targetCalories;
  final double targetProtein;

  const RecommendationScreen({
    Key? key,
    required this.targetCalories,
    required this.targetProtein,
  }) : super(key: key);

  @override
  State<RecommendationScreen> createState() => _RecommendationScreenState();
}

class _RecommendationScreenState extends State<RecommendationScreen> {
  int _selectedIndex = 0; // 0 = Makanan, 1 = Favorit

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          // Index 0: Halaman Rekomendasi Makanan
          _MakanPage(
            targetCalories: widget.targetCalories,
            targetProtein: widget.targetProtein,
          ),
          // Index 1: Halaman Favorit
          const _FavoritPage(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _selectedIndex,
        selectedItemColor: Colors.green,
        items: const [
          BottomNavigationBarItem(
              icon: Icon(Icons.restaurant), label: 'Makanan'),
          BottomNavigationBarItem(
              icon: Icon(Icons.favorite), label: 'Favorit'),
        ],
        onTap: (int index) {
          setState(() {
            _selectedIndex = index;
          });
        },
      ),
    );
  }
}

// ============================================
// HALAMAN MAKANAN (TAB 0)
// ============================================
class _MakanPage extends StatefulWidget {
  final double targetCalories;
  final double targetProtein;

  const _MakanPage({
    required this.targetCalories,
    required this.targetProtein,
  });

  @override
  State<_MakanPage> createState() => _MakanPageState();
}

class _MakanPageState extends State<_MakanPage> {
  final FirebaseService _firebaseService = FirebaseService();
  List<FoodItem> _allFoods = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadRecommendations();
  }

  Future<void> _loadRecommendations() async {
    try {
      List<FoodItem> foods = await _firebaseService.getFoodRecommendations(
        widget.targetCalories,
        widget.targetProtein,
      );
      setState(() {
        _allFoods = foods;
        _isLoading = false;
      });
    } catch (e) {
      print('Error loading recommendations: $e');
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error memuat rekomendasi: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  List<FoodItem> _getFoodsForMealTime(String mealTime) {
    double minCal, maxCal;
    switch (mealTime.toLowerCase()) {
      case 'sarapan':
        minCal = widget.targetCalories * 0.20;
        maxCal = widget.targetCalories * 0.30;
        break;
      case 'makan siang':
        minCal = widget.targetCalories * 0.30;
        maxCal = widget.targetCalories * 0.35;
        break;
      case 'makan malam':
        minCal = widget.targetCalories * 0.25;
        maxCal = widget.targetCalories * 0.30;
        break;
      default:
        return [];
    }

    return _allFoods
        .where((food) => food.calories >= minCal && food.calories <= maxCal)
        .take(3)
        .toList();
  }

  int _calculateMatchPercentage(FoodItem food) {
    double targetCalPerMeal = widget.targetCalories / 3;
    double targetProtPerMeal = widget.targetProtein / 3;

    double calDiff = (food.calories - targetCalPerMeal).abs();
    double protDiff = (food.protein - targetProtPerMeal).abs();

    double calScore = max(0, 100 - (calDiff / targetCalPerMeal * 100));
    double protScore = max(0, 100 - (protDiff / targetProtPerMeal * 100));

    return ((calScore + protScore) / 2).round();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF43A047), Color(0xFF66BB6A)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(
                        Icons.arrow_back,
                        color: Colors.black,
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Rekomendasi Makanan',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Makanan sehat sesuai kebutuhan anda',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        // Body
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _allFoods.isEmpty
              ? Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.restaurant_menu,
                    size: 64, color: Colors.grey[400]),
                const SizedBox(height: 16),
                Text(
                  'Belum ada data makanan',
                  style:
                  TextStyle(fontSize: 16, color: Colors.grey[600]),
                ),
                const SizedBox(height: 8),
                Text(
                  'Silakan tambahkan data makanan di Firebase',
                  style:
                  TextStyle(fontSize: 14, color: Colors.grey[500]),
                ),
              ],
            ),
          )
              : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _buildInfoCard(),
              const SizedBox(height: 24),
              _section(context, '🌅 Sarapan',
                  _getFoodsForMealTime('sarapan')),
              const SizedBox(height: 24),
              _section(context, '☀️ Makan Siang',
                  _getFoodsForMealTime('makan siang')),
              const SizedBox(height: 24),
              _section(context, '🌙 Makan Malam',
                  _getFoodsForMealTime('makan malam')),
              const SizedBox(height: 80),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Target Nutrisi Harian',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _infoItem(Icons.local_fire_department,
                      '${widget.targetCalories.toStringAsFixed(0)} kkal',
                      'Kalori'),
                ),
                Expanded(
                  child: _infoItem(Icons.fitness_center,
                      '${widget.targetProtein.toStringAsFixed(1)} g',
                      'Protein'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoItem(IconData icon, String value, String label) {
    return Row(
      children: [
        Icon(icon, color: Colors.green, size: 20),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text(label,
                style: TextStyle(fontSize: 12, color: Colors.grey[600])),
          ],
        ),
      ],
    );
  }

  Widget _section(BuildContext ctx, String title, List<FoodItem> foods) {
    if (foods.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
              const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: Text('Belum ada rekomendasi untuk waktu makan ini',
                    style: TextStyle(color: Colors.grey[600])),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        ...foods.map((f) => _foodCard(ctx, f)),
      ],
    );
  }

  Widget _foodCard(BuildContext ctx, FoodItem food) {
    int matchPercentage = _calculateMatchPercentage(food);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => Navigator.push(
            ctx,
            MaterialPageRoute(
                builder: (c) => DetailScreen(
                  food: food,
                  matchPercentage: matchPercentage,
                ))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(food.name,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(
                                '🔥 ${food.calories.toStringAsFixed(0)} kkal',
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.orange)),
                            const SizedBox(width: 16),
                            Text(
                                '💪 ${food.protein.toStringAsFixed(1)}g protein',
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.green)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                        color: Colors.green[100],
                        borderRadius: BorderRadius.circular(20)),
                    child: Text('$matchPercentage% match',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.green)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                    value: matchPercentage / 100,
                    minHeight: 6,
                    backgroundColor: Colors.grey[200],
                    valueColor:
                    const AlwaysStoppedAnimation(Colors.green)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================
// HALAMAN FAVORIT (TAB 1)
// ============================================
class _FavoritPage extends StatefulWidget {
  const _FavoritPage();

  @override
  State<_FavoritPage> createState() => _FavoritPageState();
}

class _FavoritPageState extends State<_FavoritPage> {
  @override
  void initState() {
    super.initState();
    // Listen ke perubahan favorit agar UI refresh
    favoritNotifier.addListener(_onFavoritChanged);
  }

  @override
  void dispose() {
    favoritNotifier.removeListener(_onFavoritChanged);
    super.dispose();
  }

  void _onFavoritChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _hapusFavorit(FoodItem food) {
    final list = List<FoodItem>.from(favoritNotifier.value);
    list.removeWhere((item) => item.id == food.id);
    favoritNotifier.value = list;
  }

  @override
  Widget build(BuildContext context) {
    final List<FoodItem> favorits = favoritNotifier.value;

    return Column(
      children: [
        // Header - sama styling dengan halaman Makanan
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF43A047), Color(0xFF66BB6A)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Favorit',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Makanan yang Anda simpan',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Body
        Expanded(
          child: favorits.isEmpty
              ? Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.favorite_border,
                    size: 64, color: Colors.grey[400]),
                const SizedBox(height: 16),
                Text(
                  'Belum ada favorit',
                  style:
                  TextStyle(fontSize: 16, color: Colors.grey[600]),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tambahkan makanan ke favorit dari halaman detail',
                  style:
                  TextStyle(fontSize: 14, color: Colors.grey[500]),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: favorits.length,
            itemBuilder: (context, index) {
              final food = favorits[index];
              return _favoritCard(context, food);
            },
          ),
        ),
      ],
    );
  }

  Widget _favoritCard(BuildContext context, FoodItem food) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (c) => DetailScreen(
                  food: food,
                  matchPercentage: 0,
                ))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(food.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text('🔥 ${food.calories.toStringAsFixed(0)} kkal',
                            style: const TextStyle(
                                fontSize: 13, color: Colors.orange)),
                        const SizedBox(width: 16),
                        Text(
                            '💪 ${food.protein.toStringAsFixed(1)}g protein',
                            style: const TextStyle(
                                fontSize: 13, color: Colors.green)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(food.category,
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey[500])),
                  ],
                ),
              ),
              // Tombol hapus dari favorit
              IconButton(
                icon: const Icon(Icons.favorite, color: Colors.red),
                onPressed: () => _hapusFavorit(food),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================
// DETAIL SCREEN - DETAIL MAKANAN
// ============================================
class DetailScreen extends StatefulWidget {
  final FoodItem food;
  final int matchPercentage;

  const DetailScreen({
    Key? key,
    required this.food,
    required this.matchPercentage,
  }) : super(key: key);

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  bool _isFavorit = false;

  @override
  void initState() {
    super.initState();
    // Cek apakah makanan ini sudah di favorit
    _isFavorit =
        favoritNotifier.value.any((item) => item.id == widget.food.id);
    favoritNotifier.addListener(_onFavoritChanged);
  }

  @override
  void dispose() {
    favoritNotifier.removeListener(_onFavoritChanged);
    super.dispose();
  }

  void _onFavoritChanged() {
    if (mounted) {
      setState(() {
        _isFavorit =
            favoritNotifier.value.any((item) => item.id == widget.food.id);
      });
    }
  }

  void _toggleFavorit() {
    final list = List<FoodItem>.from(favoritNotifier.value);
    if (_isFavorit) {
      // Hapus dari favorit
      list.removeWhere((item) => item.id == widget.food.id);
      favoritNotifier.value = list;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dihapus dari favorit'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } else {
      // Tambah ke favorit
      list.add(widget.food);
      favoritNotifier.value = list;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ditambahkan ke favorit'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Stack(
            children: [
              widget.food.imageUrl != null && widget.food.imageUrl!.isNotEmpty
                  ? Image.network(
                widget.food.imageUrl!,
                height: 250,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    height: 250,
                    color: Colors.grey[300],
                    child: const Center(
                      child: Icon(Icons.restaurant,
                          size: 64, color: Colors.grey),
                    ),
                  );
                },
              )
                  : Container(
                height: 250,
                color: Colors.grey[300],
                child: const Center(
                  child: Icon(Icons.restaurant,
                      size: 64, color: Colors.grey),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: CircleAvatar(
                    backgroundColor: Colors.white,
                    child: IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.black),
                        onPressed: () => Navigator.pop(context)),
                  ),
                ),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(widget.food.name,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    Chip(
                        label: Text(widget.food.category),
                        backgroundColor: Colors.green[100]),
                    if (widget.matchPercentage > 0)
                      Chip(
                          label: Text('${widget.matchPercentage}% Match'),
                          backgroundColor: Colors.blue[100]),
                  ],
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Informasi Gizi (per porsi)',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const Divider(height: 24),
                        _infoRow('Kalori',
                            '${widget.food.calories.toStringAsFixed(0)} kkal'),
                        _infoRow('Protein',
                            '${widget.food.protein.toStringAsFixed(1)} gram'),
                        if (widget.food.carbs != null)
                          _infoRow('Karbohidrat',
                              '${widget.food.carbs!.toStringAsFixed(1)} gram'),
                        if (widget.food.fat != null)
                          _infoRow('Lemak',
                              '${widget.food.fat!.toStringAsFixed(1)} gram'),
                        if (widget.food.fiber != null)
                          _infoRow('Serat',
                              '${widget.food.fiber!.toStringAsFixed(1)} gram'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.food.description != null &&
                    widget.food.description!.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Ukuran Porsi',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text(widget.food.description!,
                              style: const TextStyle(color: Colors.grey)),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Manfaat Kesehatan',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        _benefit(_getHealthBenefit(widget.food)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                // Tombol Favorit - toggle berdasarkan status
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _toggleFavorit,
                    icon: Icon(
                      _isFavorit ? Icons.favorite : Icons.favorite_border,
                      color: Colors.white,
                    ),
                    label: Text(
                      _isFavorit ? 'Sudah di Favorit' : 'Simpan ke Favorit',
                      style: const TextStyle(color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                      _isFavorit ? Colors.red[400] : Colors.green,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _getHealthBenefit(FoodItem food) {
    if (food.protein >= 20) {
      return 'Tinggi protein untuk pembentukan dan pemeliharaan otot';
    } else if (food.fiber != null && food.fiber! >= 5) {
      return 'Kaya serat untuk pencernaan sehat';
    } else if (food.calories < 300) {
      return 'Rendah kalori, cocok untuk menjaga berat badan';
    } else {
      return 'Memberikan energi dan nutrisi seimbang';
    }
  }

  Widget _infoRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey)),
          Text(val, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _benefit(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('✓ ',
              style: TextStyle(color: Colors.green, fontSize: 18)),
          Expanded(
              child: Text(text, style: const TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }
}