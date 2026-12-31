/// Names for the station and airport codes tickets use, so "NZM - PND"
/// reads as places. A code that isn't here is shown as it was printed.
String? stationName(String code) => _stations[code.toUpperCase()];
String? airportCity(String code) => _airports[code.toUpperCase()];

const _stations = {
  'NDLS': 'New Delhi', 'DLI': 'Old Delhi', 'NZM': 'Hazrat Nizamuddin', //
  'ANVT': 'Anand Vihar', 'DEE': 'Delhi Sarai Rohilla', 'GGN': 'Gurugram',
  'GZB': 'Ghaziabad', 'NDB': 'Nandurbar', 'PND': 'Pendra Road',
  'APR': 'Anuppur', 'SDL': 'Shahdol', 'KTE': 'Katni', 'KMZ': 'Katni Murwara',
  'JBP': 'Jabalpur', 'BSP': 'Bilaspur', 'R': 'Raipur', 'DURG': 'Durg',
  'NGP': 'Nagpur', 'BPL': 'Bhopal', 'RKMP': 'Rani Kamlapati', 'ET': 'Itarsi',
  'INDB': 'Indore', 'UJN': 'Ujjain', 'GWL': 'Gwalior', 'AGC': 'Agra Cantt',
  'MTJ': 'Mathura', 'VGLJ': 'Jhansi', 'JHS': 'Jhansi', 'SGO': 'Sagar',
  'DMO': 'Damoh', 'STA': 'Satna', 'REWA': 'Rewa', 'KURJ': 'Khajuraho',
  'CNB': 'Kanpur', 'LKO': 'Lucknow', 'LJN': 'Lucknow', 'PRYJ': 'Prayagraj',
  'BSB': 'Varanasi', 'BSBS': 'Banaras', 'DDU': 'DD Upadhyaya',
  'AY': 'Ayodhya Dham', 'AYC': 'Ayodhya Cantt', 'GKP': 'Gorakhpur',
  'PNBE': 'Patna', 'GAYA': 'Gaya', 'HWH': 'Howrah', 'SDAH': 'Sealdah',
  'KOAA': 'Kolkata', 'NJP': 'New Jalpaiguri', 'GHY': 'Guwahati',
  'RNC': 'Ranchi', 'TATA': 'Tatanagar', 'BBS': 'Bhubaneswar', 'PURI': 'Puri',
  'VSKP': 'Visakhapatnam', 'BZA': 'Vijayawada', 'SC': 'Secunderabad',
  'HYB': 'Hyderabad', 'KCG': 'Kacheguda', 'MAS': 'Chennai Central',
  'MS': 'Chennai Egmore', 'SBC': 'Bengaluru', 'SMVB': 'SMVT Bengaluru',
  'YPR': 'Yesvantpur', 'MYS': 'Mysuru', 'MAQ': 'Mangaluru', 'ERS': 'Ernakulam',
  'TVC': 'Thiruvananthapuram', 'CLT': 'Kozhikode', 'MAO': 'Madgaon',
  'THVM': 'Thivim', 'KRMI': 'Karmali', 'CSMT': 'Mumbai CSMT',
  'LTT': 'Mumbai LTT', 'MMCT': 'Mumbai Central', 'BDTS': 'Bandra Terminus',
  'DR': 'Dadar', 'KYN': 'Kalyan', 'PUNE': 'Pune', 'NK': 'Nashik Road',
  'ST': 'Surat', 'BRC': 'Vadodara', 'ADI': 'Ahmedabad', 'RJT': 'Rajkot',
  'JP': 'Jaipur', 'AII': 'Ajmer', 'JU': 'Jodhpur', 'JSM': 'Jaisalmer',
  'UDZ': 'Udaipur City', 'KOTA': 'Kota', 'SWM': 'Sawai Madhopur',
  'ABR': 'Abu Road', 'BKN': 'Bikaner', 'HW': 'Haridwar', 'RKSH': 'Rishikesh',
  'YNRK': 'Yog Nagari Rishikesh', 'DDN': 'Dehradun', 'KGM': 'Kathgodam',
  'KLK': 'Kalka', 'SML': 'Shimla', 'CDG': 'Chandigarh', 'UMB': 'Ambala',
  'LDH': 'Ludhiana', 'ASR': 'Amritsar', 'PTK': 'Pathankot', 'JAT': 'Jammu',
  'SVDK': 'Katra', 'SINA': 'Srinagar', 'MDU': 'Madurai',
  'RMM': 'Rameswaram', 'CAPE': 'Kanniyakumari', 'TPTY': 'Tirupati',
  'HPT': 'Hosapete', 'UBL': 'Hubballi',
};

const _airports = {
  'DEL': 'Delhi', 'BOM': 'Mumbai', 'NMI': 'Navi Mumbai', 'BLR': 'Bengaluru', //
  'MAA': 'Chennai', 'CCU': 'Kolkata', 'HYD': 'Hyderabad', 'PNQ': 'Pune',
  'AMD': 'Ahmedabad', 'GOI': 'Goa', 'GOX': 'Goa Mopa', 'JAI': 'Jaipur',
  'LKO': 'Lucknow', 'VNS': 'Varanasi', 'PAT': 'Patna', 'IXC': 'Chandigarh',
  'SXR': 'Srinagar', 'IXJ': 'Jammu', 'IXL': 'Leh', 'ATQ': 'Amritsar',
  'DED': 'Dehradun', 'COK': 'Kochi', 'TRV': 'Thiruvananthapuram',
  'CCJ': 'Kozhikode',
  'CNN': 'Kannur',
  'IXM': 'Madurai',
  'TRZ': 'Tiruchirappalli',
  'CJB': 'Coimbatore', 'IXE': 'Mangaluru', 'VTZ': 'Visakhapatnam',
  'VGA': 'Vijayawada', 'TIR': 'Tirupati', 'BBI': 'Bhubaneswar',
  'IXR': 'Ranchi', 'RPR': 'Raipur', 'JLR': 'Jabalpur', 'BHO': 'Bhopal',
  'IDR': 'Indore', 'NAG': 'Nagpur', 'GAU': 'Guwahati', 'IXB': 'Bagdogra',
  'IMF': 'Imphal', 'IXA': 'Agartala', 'DIB': 'Dibrugarh', 'SHL': 'Shillong',
  'IXZ': 'Port Blair', 'UDR': 'Udaipur', 'JDH': 'Jodhpur', 'JSA': 'Jaisalmer',
  'STV': 'Surat', 'BDQ': 'Vadodara', 'RAJ': 'Rajkot', 'HJR': 'Khajuraho',
  'GWL': 'Gwalior', 'AGR': 'Agra', 'AYJ': 'Ayodhya', 'GOP': 'Gorakhpur',
  'IXD': 'Prayagraj', 'KNU': 'Kanpur', 'KUU': 'Kullu', 'DHM': 'Dharamshala',
  'DXB': 'Dubai', 'AUH': 'Abu Dhabi', 'DOH': 'Doha', 'SIN': 'Singapore',
  'BKK': 'Bangkok', 'DMK': 'Bangkok', 'HKT': 'Phuket', 'KUL': 'Kuala Lumpur',
  'DPS': 'Bali', 'CMB': 'Colombo', 'KTM': 'Kathmandu', 'MLE': 'Malé',
  'LHR': 'London', 'CDG': 'Paris', 'FRA': 'Frankfurt', 'JFK': 'New York',
  'SFO': 'San Francisco', 'HAN': 'Hanoi', 'SGN': 'Ho Chi Minh City',
};

/// The city a station or airport belongs to, so leaving from Nizamuddin and
/// returning to New Delhi counts as coming home.
String cityOf(String place) {
  final p = place.toLowerCase();
  for (final e in _cities.entries) {
    if (e.value.any((w) => RegExp('\\b$w\\b').hasMatch(p))) return e.key;
  }
  return place
      .replaceAll(
        RegExp(
          r'\s+(junction|jn|cantt|cantonment|city|central|terminus|airport|railway station|bus stand|isbt|mopa)\b.*$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
}

const _cities = {
  'Delhi': [
    'delhi',
    'nizamuddin',
    'anand vihar',
    'ndls',
    'nzm',
    'dli',
    'dec',
    'dee',
    'del',
    'anvt',
    'kashmere gate',
    'sarai rohilla',
  ], //
  'Mumbai': [
    'mumbai',
    'bandra',
    'dadar',
    'lokmanya tilak',
    'bom',
    'mmct',
    'bdts',
    'dr',
    'bct',
    'csmt',
    'ltt',
    'kalyan',
  ],
  'Kolkata': ['kolkata', 'howrah', 'sealdah', 'shalimar', 'ccu', 'hwh', 'sdah', 'koaa'],
  'Chennai': ['chennai', 'madras', 'tambaram', 'maa', 'mas', 'tbm'],
  'Bengaluru': [
    'bengaluru',
    'bangalore',
    'yesvantpur',
    'smvt',
    'smvb',
    'ksr',
    'blr',
    'sbc',
    'ypr',
  ],
  'Hyderabad': ['hyderabad', 'secunderabad', 'kacheguda', 'lingampalli', 'hyd', 'sc', 'hyb', 'kcg'],
  'Goa': ['goa', 'madgaon', 'thivim', 'karmali', 'vasco', 'goi', 'gox', 'mao', 'thvm', 'krmi'],
  'Varanasi': ['varanasi', 'banaras', 'kashi', 'dd upadhyaya', 'vns', 'bsb'],
  'Prayagraj': ['prayagraj', 'allahabad', 'pryj'],
  'Ayodhya': ['ayodhya'],
  'Jhansi': ['jhansi', 'vglj', 'jhs'],
  'Bhopal': ['bhopal', 'rani kamlapati', 'rani kamalapati', 'habibganj', 'bpl', 'rkmp', 'bho', 'hbj'],
  'Kochi': ['kochi', 'ernakulam', 'cochin', 'cok', 'ers'],
  'Rishikesh': ['rishikesh', 'ynrk', 'rksh'],
};
