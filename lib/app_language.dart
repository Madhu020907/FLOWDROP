import 'package:flutter/material.dart';

enum AppLanguage {
  english('English'), hindi('हिन्दी'), telugu('తెలుగు');
  const AppLanguage(this.label);
  final String label;
}

class LanguageScope extends InheritedWidget {
  const LanguageScope({super.key, required this.language, required super.child});
  final AppLanguage language;
  @override
  bool updateShouldNotify(LanguageScope oldWidget) => oldWidget.language != language;
}

String tr(BuildContext context, String value) {
  final language = context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.language ?? AppLanguage.english;
  final entry = _labels[value];
  if (entry == null || language == AppLanguage.english) return value;
  return language == AppLanguage.hindi ? entry.$1 : entry.$2;
}

class AppText extends StatelessWidget {
  const AppText(this.data, {super.key, this.style, this.textAlign, this.maxLines, this.overflow});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  @override
  Widget build(BuildContext context) => Text(tr(context, data), style: style, textAlign: textAlign, maxLines: maxLines, overflow: overflow);
}

const _labels = <String, (String, String)>{
  'Send': ('भेजें', 'పంపండి'),
  'Receive': ('प्राप्त करें', 'స్వీకరించండి'),
  'Settings': ('सेटिंग्स', 'సెట్టింగ్‌లు'),
  'History': ('इतिहास', 'చరిత్ర'),
  'Back': ('वापस', 'వెనక్కి'),
  'Files or photos': ('फ़ाइलें या फ़ोटो', 'ఫైళ్లు లేదా ఫోటోలు'),
  'Text or link': ('टेक्स्ट या लिंक', 'టెక్స్ట్ లేదా లింక్'),
  'Browse files': ('फ़ाइलें चुनें', 'ఫైళ్లు ఎంచుకోండి'),
  'Add files': ('फ़ाइलें जोड़ें', 'ఫైళ్లు జోడించండి'),
  'Drop files here': ('फ़ाइलें यहाँ छोड़ें', 'ఫైళ్లను ఇక్కడ వదలండి'),
  'Drop to select': ('चुनने के लिए छोड़ें', 'ఎంచుకోవడానికి వదలండి'),
  'Opening picker…': ('फ़ाइल चयन खुल रहा है…', 'ఫైల్ పికర్ తెరుస్తోంది…'),
  'Enter text': ('टेक्स्ट लिखें', 'టెక్స్ట్ నమోదు చేయండి'),
  'Paste a message or link…': ('संदेश या लिंक पेस्ट करें…', 'సందేశం లేదా లింక్ పేస్ట్ చేయండి…'),
  'Nearby devices': ('आस-पास के डिवाइस', 'సమీప పరికరాలు'),
  'Scanning…': ('खोज रहे हैं…', 'వెతుకుతోంది…'),
  'No devices found': ('कोई डिवाइस नहीं मिला', 'పరికరాలు కనిపించలేదు'),
  'Scan again': ('फिर खोजें', 'మళ్లీ వెతకండి'),
  'Connect manually': ('मैन्युअल कनेक्शन', 'మాన్యువల్ కనెక్షన్'),
  'Connect manually by IP': ('IP से कनेक्ट करें', 'IP ద్వారా కనెక్ట్ చేయండి'),
  'Receiver IPv4 address': ('प्राप्तकर्ता का IPv4 पता', 'స్వీకర్త IPv4 చిరునామా'),
  'Paste IP address': ('IP पता पेस्ट करें', 'IP చిరునామా పేస్ట్ చేయండి'),
  'Back to nearby devices': ('आस-पास के डिवाइस', 'సమీప పరికరాలకు తిరిగి'),
  'Send files': ('फ़ाइलें भेजें', 'ఫైళ్లు పంపండి'),
  'Send text': ('टेक्स्ट भेजें', 'టెక్స్ట్ పంపండి'),
  'Sending…': ('भेज रहे हैं…', 'పంపుతోంది…'),
  'Connecting…': ('कनेक्ट हो रहा है…', 'కనెక్ట్ అవుతోంది…'),
  'Connecting securely…': ('सुरक्षित कनेक्शन…', 'సురక్షిత కనెక్షన్…'),
  'Choose what to share first.': ('पहले फ़ाइल या टेक्स्ट चुनें।', 'ముందు ఫైల్ లేదా టెక్స్ట్ ఎంచుకోండి.'),
  'Discoverable': ('खोज के लिए उपलब्ध', 'గుర్తించడానికి సిద్ధం'),
  'Listening by IP': ('IP से उपलब्ध', 'IP ద్వారా అందుబాటులో'),
  'Receiving…': ('प्राप्त कर रहे हैं…', 'స్వీకరిస్తోంది…'),
  'Transfer complete.': ('ट्रांसफ़र पूरा हुआ।', 'బదిలీ పూర్తయింది.'),
  'Transfer complete. All files saved.': ('ट्रांसफ़र पूरा हुआ। सभी फ़ाइलें सहेजी गईं।', 'బదిలీ పూర్తయింది. అన్ని ఫైళ్లు సేవ్ అయ్యాయి.'),
  'Offline': ('ऑफ़लाइन', 'ఆఫ్‌లైన్'),
  'Start receiving': ('प्राप्त करना शुरू करें', 'స్వీకరించడం ప్రారంభించండి'),
  'Stop receiving': ('प्राप्त करना रोकें', 'స్వీకరించడం ఆపండి'),
  'Please wait…': ('कृपया प्रतीक्षा करें…', 'దయచేసి వేచి ఉండండి…'),
  'Save destination': ('सहेजने का स्थान', 'సేవ్ చేసే స్థానం'),
  'Connection details': ('कनेक्शन विवरण', 'కనెక్షన్ వివరాలు'),
  'Local IPv4 addresses': ('स्थानीय IPv4 पते', 'స్థానిక IPv4 చిరునామాలు'),
  'Checking network…': ('नेटवर्क जाँच…', 'నెట్‌వర్క్ తనిఖీ…'),
  'No local IPv4 address found. Connect to a local network.': ('स्थानीय IPv4 पता नहीं मिला। नेटवर्क से जुड़ें।', 'స్థానిక IPv4 చిరునామా లేదు. నెట్‌వర్క్‌కు కనెక్ట్ చేయండి.'),
  'Appearance': ('दिखावट', 'రూపం'),
  'Automatic': ('स्वचालित', 'ఆటోమేటిక్'),
  'Light': ('लाइट', 'లైట్'),
  'Dark': ('डार्क', 'డార్క్'),
  'Black': ('ब्लैक', 'బ్లాక్'),
  'Language': ('भाषा', 'భాష'),
  'Your device': ('आपका डिवाइस', 'మీ పరికరం'),
  'Edit name': ('नाम बदलें', 'పేరు మార్చండి'),
  'Generate new name': ('नया नाम बनाएँ', 'కొత్త పేరు రూపొందించండి'),
  'Edit device name': ('डिवाइस नाम बदलें', 'పరికరం పేరు మార్చండి'),
  'Device name': ('डिवाइस नाम', 'పరికరం పేరు'),
  'Storage & history': ('स्टोरेज और इतिहास', 'నిల్వ & చరిత్ర'),
  'Change save folder': ('सहेजने का फ़ोल्डर बदलें', 'సేవ్ ఫోల్డర్ మార్చండి'),
  'Clear history': ('इतिहास मिटाएँ', 'చరిత్ర తొలగించండి'),
  'Network check': ('नेटवर्क जाँच', 'నెట్‌వర్క్ తనిఖీ'),
  'No local IPv4 addresses detected': ('स्थानीय IPv4 पते नहीं मिले', 'స్థానిక IPv4 చిరునామాలు లేవు'),
  'Local network addresses detected': ('स्थानीय नेटवर्क पते मिले', 'స్థానిక నెట్‌వర్క్ చిరునామాలు ఉన్నాయి'),
  'Receiver IP for connection test': ('जाँच के लिए प्राप्तकर्ता IP', 'కనెక్షన్ తనిఖీకి స్వీకర్త IP'),
  'Test connection': ('कनेक्शन जाँचें', 'కనెక్షన్ పరీక్షించండి'),
  'Checking…': ('जाँच रहे हैं…', 'తనిఖీ చేస్తోంది…'),
  'Frequently asked questions': ('अक्सर पूछे जाने वाले प्रश्न', 'తరచుగా అడిగే ప్రశ్నలు'),
  'Search FAQs': ('प्रश्न खोजें', 'ప్రశ్నలు వెతకండి'),
  'All': ('सभी', 'అన్నీ'),
  'Connection': ('कनेक्शन', 'కనెక్షన్'),
  'Security': ('सुरक्षा', 'భద్రత'),
  'Files': ('फ़ाइलें', 'ఫైళ్లు'),
  'Devices': ('डिवाइस', 'పరికరాలు'),
  'Received history': ('प्राप्त फ़ाइलों का इतिहास', 'స్వీకరించిన ఫైళ్ల చరిత్ర'),
  'No received files yet': ('अभी कोई फ़ाइल नहीं मिली', 'ఇంకా ఫైళ్లు స్వీకరించలేదు'),
  'Go to Receive': ('प्राप्त करें पर जाएँ', 'స్వీకరణకు వెళ్లండి'),
  'Open file': ('फ़ाइल खोलें', 'ఫైల్ తెరవండి'),
  'Saved location': ('सहेजा गया स्थान', 'సేవ్ చేసిన స్థానం'),
  'Transfer activity': ('ट्रांसफ़र गतिविधि', 'బదిలీ కార్యకలాపం'),
  'Details': ('विवरण', 'వివరాలు'),
  'Transfer complete. Receiver confirmed that the file was saved.': ('ट्रांसफ़र पूरा हुआ। फ़ाइल सहेजी गई।', 'బదిలీ పూర్తయింది. ఫైల్ సేవ్ అయింది.'),
  'Clear selection': ('चयन हटाएँ', 'ఎంపిక తొలగించండి'),
  'Remove selected file': ('चुनी फ़ाइल हटाएँ', 'ఎంచుకున్న ఫైల్ తొలగించండి'),
  'Incoming connection': ('आने वाला कनेक्शन', 'వస్తున్న కనెక్షన్'),
  'Verify secure connection': ('सुरक्षित कनेक्शन सत्यापित करें', 'సురక్షిత కనెక్షన్ ధృవీకరించండి'),
  'Compare the entire code on both devices.': ('दोनों डिवाइस पर पूरा कोड मिलाएँ।', 'రెండు పరికరాల్లో పూర్తి కోడ్ పోల్చండి.'),
  'Approve only if all groups match and you recognize the device.': ('सभी समूह समान हों और डिवाइस पहचानते हों तभी स्वीकार करें।', 'అన్ని కోడ్ సమూహాలు సరిపోలితే, పరికరం తెలిసినప్పుడు మాత్రమే ఆమోదించండి.'),
  'Codes match': ('कोड समान हैं', 'కోడ్‌లు సరిపోలాయి'),
  'Cancel': ('रद्द करें', 'రద్దు చేయండి'),
  'Close': ('बंद करें', 'మూసివేయండి'),
  'Save': ('सहेजें', 'సేవ్ చేయండి'),
  'Encrypted transfers': ('एन्क्रिप्टेड ट्रांसफ़र', 'ఎన్‌క్రిప్టెడ్ బదిలీలు'),
  'Refresh': ('रीफ़्रेश', 'రిఫ్రెష్'),
  'Refresh network addresses': ('नेटवर्क पते रीफ़्रेश करें', 'నెట్‌వర్క్ చిరునామాలు రిఫ్రెష్ చేయండి'),
  'Clear search': ('खोज हटाएँ', 'శోధన తొలగించండి'),
  'Storage is loading…': ('स्टोरेज लोड हो रहा है…', 'నిల్వ లోడ్ అవుతోంది…'),
};
