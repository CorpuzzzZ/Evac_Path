// Built-in accounts for testing the web <-> ESP32 connection.
//
// TEST ONLY: these passwords are part of the app, so anyone who can open the
// web app can read them. On first launch they are stored hashed on the device;
// change them in the app (Change password / Reset Staff password), and replace
// this with real accounts before EvacPath is used for real.

const builtInAdminEmail = 'admin@gmail.com';
const builtInStaffEmail = 'staff@gmail.com';
const builtInPassword = 'password1234';

/// Passed to AuthStore so the "Set up accounts" screen is skipped.
const builtInAccounts = (
  adminUsername: builtInAdminEmail,
  adminPassword: builtInPassword,
  staffUsername: builtInStaffEmail,
  staffPassword: builtInPassword,
);
