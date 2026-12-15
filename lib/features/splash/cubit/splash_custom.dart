sealed class SplashCustom {
  const SplashCustom();

  const factory SplashCustom.redirectToWelcome() = SplashRedirectToWelcome;
  const factory SplashCustom.redirectToEmailSignup(String email) =
      SplashRedirectToEmailSignup;
  const factory SplashCustom.noInternet() = NoInternet;
  const factory SplashCustom.experiencingIssues() = ExperiencingIssues;
  const factory SplashCustom.retrying() = SplashRetrying;
  const factory SplashCustom.certificatesInitialized() =
      SplashCertificatesInitialized;
}

class SplashRedirectToWelcome extends SplashCustom {
  const SplashRedirectToWelcome();
}

class SplashRedirectToEmailSignup extends SplashCustom {
  const SplashRedirectToEmailSignup(this.email);
  final String email;
}

class NoInternet extends SplashCustom {
  const NoInternet();
}

class ExperiencingIssues extends SplashCustom {
  const ExperiencingIssues();
}

class SplashRetrying extends SplashCustom {
  const SplashRetrying();
}

class SplashCertificatesInitialized extends SplashCustom {
  const SplashCertificatesInitialized();
}
