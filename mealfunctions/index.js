const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();

async function sendMealNotification(title, body) {
  const tokensSnapshot = await admin.firestore().collection("tokens").get();
  const tokens = tokensSnapshot.docs.map(doc => doc.id);
  if (tokens.length === 0) return;

  const message = {
    notification: { title, body },
    tokens,
  };

  await admin.messaging().sendMulticast(message);
}

// Breakfast 8 AM
exports.breakfastReminder = functions.pubsub
  .schedule("0 8 * * *")
  .timeZone("Asia/Kathmandu")
  .onRun(async () => {
    await sendMealNotification("Breakfast Time 🍳", "Please eat your breakfast ❤️");
  });

// Lunch 1 PM
exports.lunchReminder = functions.pubsub
  .schedule("0 13 * * *")
  .timeZone("Asia/Kathmandu")
  .onRun(async () => {
    await sendMealNotification("Lunch Time 🍛", "Don't skip lunch 🥺");
  });

// Dinner 7 PM
exports.dinnerReminder = functions.pubsub
  .schedule("0 19 * * *")
  .timeZone("Asia/Kathmandu")
  .onRun(async () => {
    await sendMealNotification("Dinner Time 🍽", "Dinner time ❤️");
  });