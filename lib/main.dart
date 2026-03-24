import 'dart:typed_data';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'firebase_options.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();
final FirebaseMessaging messaging = FirebaseMessaging.instance;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Local notifications
  const AndroidInitializationSettings androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const InitializationSettings initSettings =
      InitializationSettings(android: androidSettings);
  await flutterLocalNotificationsPlugin.initialize(settings: initSettings);

  tz.initializeTimeZones();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Eat Reminder ❤️',
      theme: ThemeData(primarySwatch: Colors.pink),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool breakfast = false;
  bool lunch = false;
  bool dinner = false;

  String? breakfastPhoto;
  String? lunchPhoto;
  String? dinnerPhoto;

  bool isUploadingBreakfast = false;
  bool isUploadingLunch = false;
  bool isUploadingDinner = false;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  @override
  void initState() {
    super.initState();
    saveFcmToken();
    loadMealData();
    scheduleLocalNotifications();
  }

  // Save device token to Firestore
  void saveFcmToken() async {
    String? token = await messaging.getToken();
    if (token != null) {
      await _firestore.collection("tokens").doc("gfToken").set({
        "token": token,
        "createdAt": FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> loadMealData() async {
    var doc = await _firestore.collection("meals").doc("today").get();
    if (doc.exists) {
      setState(() {
        breakfast = doc.data()?["breakfast"] ?? false;
        lunch = doc.data()?["lunch"] ?? false;
        dinner = doc.data()?["dinner"] ?? false;
        breakfastPhoto = doc.data()?["breakfastPhoto"];
        lunchPhoto = doc.data()?["lunchPhoto"];
        dinnerPhoto = doc.data()?["dinnerPhoto"];
      });
    }
  }

  Future<void> saveMeal(String meal, bool value, [String? photoUrl]) async {
    Map<String, dynamic> data = {meal: value};
    if (photoUrl != null) data["${meal}Photo"] = photoUrl;
    await _firestore
        .collection("meals")
        .doc("today")
        .set(data, SetOptions(merge: true));
  }

  bool getMealValue(String meal) {
    if (meal == "breakfast") return breakfast;
    if (meal == "lunch") return lunch;
    return dinner;
  }

  Future<void> pickPhoto(String meal) async {
    setState(() {
      if (meal == "breakfast") isUploadingBreakfast = true;
      if (meal == "lunch") isUploadingLunch = true;
      if (meal == "dinner") isUploadingDinner = true;
    });

    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: kIsWeb,
    );

    if (result != null) {
      String fileName = "${meal}_${DateTime.now().millisecondsSinceEpoch}";
      String downloadUrl = "";

      try {
        if (kIsWeb) {
          Uint8List? fileBytes = result.files.first.bytes;
          if (fileBytes != null) {
            UploadTask uploadTask =
                _storage.ref("meal_photos/$fileName").putData(fileBytes);
            TaskSnapshot snapshot = await uploadTask;
            downloadUrl = await snapshot.ref.getDownloadURL();
          }
        } else {
          final path = result.files.first.path!;
          UploadTask uploadTask =
              _storage.ref("meal_photos/$fileName").putFile(File(path));
          TaskSnapshot snapshot = await uploadTask;
          downloadUrl = await snapshot.ref.getDownloadURL();
        }

        setState(() {
          if (meal == "breakfast") breakfastPhoto = downloadUrl;
          if (meal == "lunch") lunchPhoto = downloadUrl;
          if (meal == "dinner") dinnerPhoto = downloadUrl;
        });

        saveMeal(meal, getMealValue(meal), downloadUrl);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Photo uploaded for $meal")),
        );
      } finally {
        setState(() {
          if (meal == "breakfast") isUploadingBreakfast = false;
          if (meal == "lunch") isUploadingLunch = false;
          if (meal == "dinner") isUploadingDinner = false;
        });
      }
    } else {
      setState(() {
        if (meal == "breakfast") isUploadingBreakfast = false;
        if (meal == "lunch") isUploadingLunch = false;
        if (meal == "dinner") isUploadingDinner = false;
      });
    }
  }

  void deletePhoto(String meal) {
    setState(() {
      if (meal == "breakfast") breakfastPhoto = null;
      if (meal == "lunch") lunchPhoto = null;
      if (meal == "dinner") dinnerPhoto = null;
    });
    saveMeal(meal, getMealValue(meal), null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Photo removed for $meal")),
    );
  }

  void scheduleLocalNotifications() {
    void scheduleMeal(String id, String title, String body, int hour, int minute) {
      final androidDetails = AndroidNotificationDetails(
        id,
        title,
        channelDescription: "Meal Reminder",
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
      );
      final details = NotificationDetails(android: androidDetails);

      tz.TZDateTime now = tz.TZDateTime.now(tz.local);
      tz.TZDateTime scheduled =
          tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      if (scheduled.isBefore(now)) scheduled = scheduled.add(const Duration(days: 1));

      flutterLocalNotificationsPlugin.zonedSchedule(
        id: id.hashCode,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );

      // Also send FCM immediately for testing / manual trigger
      sendFcmNotification(title: title, body: body);
    }

    scheduleMeal("breakfast", "Breakfast Time 🍳", "Time to eat your breakfast!", 8, 0);
    scheduleMeal("lunch", "Lunch Time 🍛", "Time to eat lunch!", 13, 0);
    scheduleMeal("dinner", "Dinner Time 🍽", "Time for dinner!", 19, 0);
  }

  // Send FCM notification manually
  Future<void> sendFcmNotification({required String title, required String body}) async {
    var doc = await FirebaseFirestore.instance.collection("tokens").doc("gfToken").get();
    if (!doc.exists) return;
    String token = doc['token'];

    final serverKey = "YOUR_SERVER_KEY_HERE"; // Replace with your FCM server key

    await http.post(
      Uri.parse("https://fcm.googleapis.com/fcm/send"),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'key=$serverKey',
      },
      body: jsonEncode({
        'to': token,
        'notification': {
          'title': title,
          'body': body,
          'sound': 'default',
        },
        'priority': 'high',
      }),
    );
  }

  void submitAllMeals() {
    saveMeal("breakfast", breakfast, breakfastPhoto);
    saveMeal("lunch", lunch, lunchPhoto);
    saveMeal("dinner", dinner, dinnerPhoto);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("All meals saved! ✅")),
    );

    // Optionally trigger FCM reminder manually
    sendFcmNotification(title: "Meal Reminder 🍽", body: "Don't forget to eat your meals today!");
  }

  @override
  Widget build(BuildContext context) {
    double screenWidth = MediaQuery.of(context).size.width;
    double containerWidth = screenWidth < 450 ? screenWidth * 0.95 : 420;
    int mealsCompleted =
        (breakfast ? 1 : 0) + (lunch ? 1 : 0) + (dinner ? 1 : 0);

    return Scaffold(
      backgroundColor: const Color(0xfffdecef),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Container(
              width: containerWidth,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(25),
              ),
              child: Column(
                children: [
                  const Text(
                    "Hey Baby ❤️",
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.pink),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "Don't forget to eat well today 🥺",
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  mealCard(
                    title: "Breakfast 🍳",
                    time: "08:00 AM",
                    value: breakfast,
                    isUploading: isUploadingBreakfast,
                    photoName: breakfastPhoto,
                    onChanged: (val) => setState(() => breakfast = val),
                    onAddPhoto: () => pickPhoto("breakfast"),
                    onDeletePhoto: () => deletePhoto("breakfast"),
                  ),
                  const SizedBox(height: 12),
                  mealCard(
                    title: "Lunch 🍛",
                    time: "01:00 PM",
                    value: lunch,
                    isUploading: isUploadingLunch,
                    photoName: lunchPhoto,
                    onChanged: (val) => setState(() => lunch = val),
                    onAddPhoto: () => pickPhoto("lunch"),
                    onDeletePhoto: () => deletePhoto("lunch"),
                  ),
                  const SizedBox(height: 12),
                  mealCard(
                    title: "Dinner 🍽",
                    time: "07:00 PM",
                    value: dinner,
                    isUploading: isUploadingDinner,
                    photoName: dinnerPhoto,
                    onChanged: (val) => setState(() => dinner = val),
                    onAddPhoto: () => pickPhoto("dinner"),
                    onDeletePhoto: () => deletePhoto("dinner"),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: submitAllMeals,
                    icon: const Icon(Icons.save),
                    label: const Text("Submit All Meals"),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.pink,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 30, vertical: 15),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 25),
                  Stack(
                    children: [
                      Container(
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.pink.shade100,
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: 12,
                        width: (containerWidth - 40) * (mealsCompleted / 3),
                        decoration: BoxDecoration(
                          color: Colors.pink,
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Meals completed: $mealsCompleted / 3",
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget mealCard({
    required String title,
    required String time,
    required bool value,
    required bool isUploading,
    required String? photoName,
    required Function(bool) onChanged,
    required VoidCallback onAddPhoto,
    required VoidCallback onDeletePhoto,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(25),
        boxShadow: [
          BoxShadow(
            color: Colors.pink.withOpacity(0.15),
            blurRadius: 15,
            spreadRadius: 3,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(time, style: const TextStyle(color: Colors.grey)),
                ],
              ),
              Switch(
                value: value,
                activeThumbColor: Colors.pink,
                onChanged: (val) => onChanged(val),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: onAddPhoto,
                icon: isUploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera),
                label: Text(photoName != null
                    ? (isUploading ? "Uploading..." : "Change Photo")
                    : (isUploading ? "Uploading..." : "Add Photo 📸")),
              ),
              const SizedBox(width: 10),
              if (photoName != null)
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: onDeletePhoto,
                ),
            ],
          ),
        ],
      ),
    );
  }
}