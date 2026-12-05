/// Made-up bank, card, UPI and wallet messages in the shapes Indian banks
/// send. No real accounts or people. Shared by the parser, ingest and
/// summary tests.
library;

class Sample {
  const Sample(this.sender, this.body, {this.expect});
  final String sender, body;

  /// null = must be ignored (not a transaction).
  final Expect? expect;
}

class Expect {
  const Expect(
    this.minor,
    this.direction,
    this.kind, {
    this.account,
    this.ref,
    this.merchant,
    this.bank,
    this.currency = 'INR',
  });
  final int minor;
  final String direction, kind;
  final String? account, ref, merchant, bank;
  final String currency;
}

const transactions = <Sample>[
  // HDFC
  Sample(
    'VM-HDFCBK',
    'Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 03/12/26\nRef 433712345678\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808',
    expect: Expect(
      25000,
      'debit',
      'purchase',
      account: '1234',
      ref: '433712345678',
      merchant: 'SWIGGY',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'AD-HDFCBK',
    'Spent Rs.1,299 On HDFC Bank Card 5678 At AMAZON PAY INDIA On 2026-12-03:14:22:10.Not You? To Block+Reissue Call 18002323232/SMS BLOCK CC 5678 to 7308080808',
    expect: Expect(
      129900,
      'debit',
      'purchase',
      account: '5678',
      merchant: 'AMAZON PAY INDIA',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'VM-HDFCBK',
    'Credit Alert!\nRs.50,000.00 credited to HDFC Bank A/c XX1234 on 01-12-26 from VPA employer@icici (UPI 433798765432)',
    expect: Expect(
      5000000,
      'credit',
      'income',
      account: '1234',
      ref: '433798765432',
      merchant: 'employer@icici',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'VM-HDFCBK',
    'Rs.1,299.00 refunded to your HDFC Bank Card 5678 by AMAZON PAY INDIA on 05-12-26.',
    expect: Expect(
      129900,
      'credit',
      'refund',
      account: '5678',
      merchant: 'AMAZON PAY INDIA',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'VM-HDFCBK',
    'Your UPI transaction of Rs.250.00 to SWIGGY has failed. Amount if debited will be refunded. Ref 433799990000 -HDFC Bank',
    expect: Expect(
      25000,
      'debit',
      'failed',
      ref: '433799990000',
      bank: 'HDFC Bank',
    ),
  ),
  // SBI
  Sample(
    'AD-SBIUPI',
    'Dear UPI user A/C X1234 debited by 250.0 on date 03Dec26 trf to SWIGGY Refno 433712345678. If not u? call 1800111109. -SBI',
    expect: Expect(
      25000,
      'debit',
      'purchase',
      account: '1234',
      ref: '433712345678',
      merchant: 'SWIGGY',
      bank: 'SBI',
    ),
  ),
  Sample(
    'AD-SBIUPI',
    'Dear SBI UPI User, ur A/cX9012 credited by Rs500 on 03Dec26 by  (Ref no 433711112222)',
    expect: Expect(
      50000,
      'credit',
      'income',
      account: '9012',
      ref: '433711112222',
      bank: 'SBI',
    ),
  ),
  Sample(
    'BZ-SBIINB',
    'Rs.2000.00 withdrawn at ATM S1AN0001 from A/c XX9012 on 03-12-26. Avl Bal Rs.12,345.67 -SBI',
    expect: Expect(
      200000,
      'debit',
      'cashWithdrawal',
      account: '9012',
      bank: 'SBI',
    ),
  ),
  // ICICI
  Sample(
    'JD-ICICIT',
    'ICICI Bank Acct XX234 debited for Rs 450.00 on 03-Dec-26; ZOMATO credited. UPI:433755556666. Call 18002662 for dispute. SMS BLOCK 234 to 9215676766.',
    expect: Expect(
      45000,
      'debit',
      'purchase',
      account: '234',
      ref: '433755556666',
      merchant: 'ZOMATO',
      bank: 'ICICI Bank',
    ),
  ),
  Sample(
    'JD-ICICIB',
    'INR 2,450.00 spent using ICICI Bank Card XX9876 on 03-Dec-26 on FLIPKART. Avl Limit: INR 1,47,550.00. If not you, call 1800 2662/SMS BLOCK 9876 to 9215676766',
    expect: Expect(
      245000,
      'debit',
      'purchase',
      account: '9876',
      merchant: 'FLIPKART',
      bank: 'ICICI Bank',
    ),
  ),
  Sample(
    'JD-ICICIT',
    'Rs 450.00 reversed to your ICICI Bank Acct XX234 on 04-Dec-26 for UPI txn 433755556666.',
    expect: Expect(
      45000,
      'credit',
      'reversal',
      account: '234',
      ref: '433755556666',
      bank: 'ICICI Bank',
    ),
  ),
  Sample(
    'JD-ICICIB',
    'Payment of Rs 15,000.00 received towards your ICICI Bank Credit Card XX9876 on 05-Dec-26. Thank you.',
    expect: Expect(
      1500000,
      'credit',
      'cardBillPayment',
      account: '9876',
      bank: 'ICICI Bank',
    ),
  ),
  // Axis
  Sample(
    'AX-AXISBK',
    'INR 120.00 debited\nA/c no. XX5678\n03-12-26, 09:14:22\nUPI/P2M/433700001111/UBER INDIA\nNot you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank',
    expect: Expect(
      12000,
      'debit',
      'purchase',
      account: '5678',
      ref: '433700001111',
      merchant: 'UBER INDIA',
      bank: 'Axis Bank',
    ),
  ),
  // Kotak
  Sample(
    'VK-KOTAKB',
    'Sent Rs.300.00 from Kotak Bank AC X4321 to rahul.s@okaxis on 03-12-26.UPI Ref 433722223333. Not you, https://kotak.com/KBANKT/Fraud',
    expect: Expect(
      30000,
      'debit',
      'purchase',
      account: '4321',
      ref: '433722223333',
      merchant: 'rahul.s@okaxis',
      bank: 'Kotak Bank',
    ),
  ),
  // Salary, card bill from a bank account, investment
  Sample(
    'VM-HDFCBK',
    'Rs.85,000.00 credited to A/c XX1234 on 01-12-26 by NEFT-SALARY ACME TECH PVT LTD. Avl bal Rs.1,02,345.00 -HDFC Bank',
    expect: Expect(
      8500000,
      'credit',
      'income',
      account: '1234',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'VM-HDFCBK',
    'Rs.15,000.00 debited from A/c XX1234 on 05-12-26 to CRED CLUB credit card bill. Ref 433744445555 -HDFC Bank',
    expect: Expect(
      1500000,
      'debit',
      'cardBillPayment',
      account: '1234',
      ref: '433744445555',
      bank: 'HDFC Bank',
    ),
  ),
  Sample(
    'VM-HDFCBK',
    'Rs.5,000.00 debited from A/c XX1234 on 05-12-26 towards SIP Mutual Fund via Indian Clearing Corp. Ref 433766667777 -HDFC Bank',
    expect: Expect(
      500000,
      'debit',
      'investment',
      account: '1234',
      ref: '433766667777',
      bank: 'HDFC Bank',
    ),
  ),
  // Wallet and foreign currency
  Sample(
    'VM-PAYTMB',
    'Paid Rs.99 to Netflix from Paytm Balance. Updated Balance: Paytm Wallet- Rs 150. More details: paytm.me/x',
    expect: Expect(
      9900,
      'debit',
      'purchase',
      account: 'WLT',
      merchant: 'Netflix',
      bank: 'Paytm',
    ),
  ),
  Sample(
    'JD-ICICIB',
    'USD 12.99 spent using ICICI Bank Card XX9876 on 04-Dec-26 on SPOTIFY. Avl Limit: INR 1,40,000.00.',
    expect: Expect(
      1299,
      'debit',
      'purchase',
      account: '9876',
      merchant: 'SPOTIFY',
      bank: 'ICICI Bank',
      currency: 'USD',
    ),
  ),
  // Payment app alerts (notification title and text).
  Sample(
    'Google Pay',
    '₹250 paid to Swiggy',
    expect: Expect(
      25000,
      'debit',
      'purchase',
      merchant: 'Swiggy',
      bank: 'Google Pay',
    ),
  ),
  Sample(
    'Google Pay',
    '₹500 received. Rahul Sharma paid you',
    expect: Expect(
      50000,
      'credit',
      'income',
      merchant: 'Rahul Sharma',
      bank: 'Google Pay',
    ),
  ),
  Sample(
    'PhonePe',
    'Received ₹1,200 from Priya Nair. Credited to your account',
    expect: Expect(120000, 'credit', 'income', bank: 'PhonePe'),
  ),
  Sample(
    'PhonePe',
    'Paid ₹180 to Rapido. Payment successful',
    expect: Expect(
      18000,
      'debit',
      'purchase',
      merchant: 'Rapido',
      bank: 'PhonePe',
    ),
  ),
];

const notTransactions = <Sample>[
  Sample(
    'PhonePe',
    'Payment of ₹250 to Swiggy is pending. We will update you shortly.',
  ),
  Sample('Google Pay', 'Get ₹50 cashback on your next bill payment'),
  Sample('Paytm', 'Pay ₹1,499 for your Airtel bill due tomorrow'),
  Sample(
    'VM-HDFCBK',
    '123456 is your OTP for txn of Rs.2,450.00 at FLIPKART on HDFC Bank Card 5678. Do not share it with anyone.',
  ),
  Sample(
    'VM-HDFCBK',
    'Get a pre-approved personal loan of up to Rs 5,00,000 at 10.5%. Apply now: hdfc.bank/pl',
  ),
  Sample(
    'VK-KOTAKB',
    'rahul.s@okaxis has requested Rs 300 from you on Kotak UPI. Approve the request in the app.',
  ),
  Sample(
    'JD-ICICIB',
    'Your ICICI Bank Credit Card XX9876 bill of Rs 15,000.00 is due on 10-Dec-26. Minimum amount due Rs 750.',
  ),
  Sample(
    'VM-HDFCBK',
    'Rs.649.00 will be debited from A/c XX1234 on 07-12-26 towards NETFLIX mandate.',
  ),
  Sample(
    'AD-SBIINB',
    'Available balance is Rs 12,000.00 in your A/c XX9012 as on 03-12-26.',
  ),
  Sample(
    '+919812345678',
    'Rs.5,000 credited to your account, click link to claim your reward',
  ),
  Sample(
    'VM-AMAZON',
    'Your order of Rs 1,299 has been shipped and will arrive tomorrow.',
  ),
];
