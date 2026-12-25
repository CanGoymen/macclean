<p align="center"><img src="docs/ikon.png" width="128" alt="MacClean"></p>
<h1 align="center">MacClean</h1>
<p align="center">MacBook'un çentiğinde yaşayan, ücretsiz ve küçük bir temizleyici.</p>
<p align="center"><a href="README.md">English</a> · Türkçe</p>
<p align="center"><a href="https://github.com/CanGoymen/macclean/releases/latest"><b>⬇︎ DMG'yi indir</b></a></p>

<p align="center"><img src="docs/panel.png" width="500" alt="Çentikten açılan küçük panel"></p>

Fareyi çentiğe götür: siyah bölge aşağı inip büyür. Boş alanı, CPU, GPU ve RAM kullanımını, çip sıcaklığını ve
çentiğin arkasında kalan menü çubuğu simgelerini gösterir. Uygulama kapalıyken yaklaşık 10 MB RAM kullanır.

| Büyük dosyalar | RAM, CPU ve GPU | Sürükle, bırak, kapansın |
|---|---|---|
| ![Büyük dosyalar](docs/dosyalar.png) | ![RAM listesi](docs/ram.png) | ![Süpürge](docs/surukle.png) |

<sub>Görüntüler örnek verilerle hazırlanmıştır.</sub>

## Kurulum

1. [Son sürümden](https://github.com/CanGoymen/macclean/releases/latest) DMG'yi indir, MacClean'i Applications'a sürükle.
2. Aç ve fareyi çentiğe götür. Menü çubuğunda ya da Dock'ta simgesi yoktur.
3. Her açılışta gelsin istersen: panele tıkla, **⋯ > Girişte Başlat**.

macOS 13 veya üstü, Apple Silicon ve Intel. Çentiği olmayan Mac'lerde ekranın üst ortasında durur.

Arayüz Mac'in diline göre Türkçe veya İngilizcedir. Yalnızca MacClean için değiştirmek istersen: Sistem Ayarları > Genel >
Dil ve Bölge > Uygulamalar.

## Neler yapar

- **Boş alana tıkla:** ev klasöründeki 50 MB üstü en büyük 50 dosya. Sürüklemeye başlayınca alttan çıkan süpürgeye
  bırakılan dosya Çöp Sepeti'ne gider. Finder'dan çentiğe de dosya sürüklenebilir.
- **Temizle:** uygulama önbelleklerini ve Xcode DerivedData'yı siler.
- **RAM, CPU veya GPU'ya tıkla:** en çok kullanan uygulamalar. Süpürgeye bırakılan uygulama kapatılır.
- **Kullanılmayanlar:** 1 saattir öne gelmeyen, 500 MB'tan çok RAM ya da en az %5 CPU/GPU kullanan uygulamaları önerir ve
  tek düğmeyle kapatır.
- **Gizli ikonlar:** çentiğin arkasında kalan menü çubuğu ikonlarını gösterir. Tıklayınca açılır, ⌘ ile sıralanır.

## Neyi siler, neyi silmez

- **Temizle kalıcı siler**, ama yalnızca `~/Library/Caches` altındaki tanınan uygulama önbelleklerini ve DerivedData'yı.
  Açık uygulamalar, Apple önbellekleri ve tanınmayan klasörler atlanır. Liste: [Core.swift](Sources/Core.swift).
- Dosyalar kalıcı silinmez, Çöp Sepeti'ne taşınır. Belgeler gibi ana klasörler ve sistem klasörleri korunur.
- Uygulamalara önce normal kapanma isteği gider; kaydedilmemiş iş varsa sorabilirler. 5 saniyede kapanmayan uygulamayı
  yeniden bırakmak zorla kapatır. Komut satırı işlemleri sormadan kapanır.
- Hiçbir şey kendiliğinden silinmez veya kapatılmaz.

## İzinler ve gizlilik

MacClean ağa bağlanmaz ve veri toplamaz. İki izin de isteğe bağlıdır:

- **Erişilebilirlik:** gizli ikonları bulup tıklamak için.
- **Ekran Kaydı:** gizli ikonların asıl simgelerini göstermek için. İlk kez gizli ikon bulununca bir defa sorulur. Yalnızca o küçük
  pencereler yakalanır, diske yazılmaz. İzin yoksa uygulama ikonları gösterilir.

Büyük dosyaları ararken macOS, Belgeler ve İndirilenler gibi klasörler için ayrıca izin sorabilir. GPU listesi ve sıcaklık
Apple'ın belgelemediği arayüzlerden okunur; bir macOS güncellemesinden sonra çalışmayabilir.

## Kaynaktan derleme

Bağımlılığı yoktur, Xcode komut satırı araçları yeterlidir.

    ./build.sh      # build/MacClean.app
    ./test.sh       # yalnızca geçici klasörde çalışır

Bu proje, iMobie'nin aynı adlı ürünüyle ilişkili değildir.

[MIT](LICENSE)
