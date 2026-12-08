#import <Cocoa/Cocoa.h>
#import <xpc/xpc.h>
#import <math.h>

@interface RevivalController : NSObject <NSApplicationDelegate>
@property NSWindow *window;
@property NSTextField *statusLabel;
@property NSTextField *detailLabel;
@property NSPopUpButton *sourcePopup;
@property NSPopUpButton *meterPopup;
@property NSLevelIndicator *leftLevel;
@property NSLevelIndicator *rightLevel;
@property NSTextField *errorLabel;
@property NSTimer *timer;
@property xpc_connection_t connection;
@property BOOL pending;
@property BOOL available;
@property BOOL statusOutstanding;
@property NSUInteger sequence;
@property NSUInteger appliedSequence;
@property NSString *savedSource;
@property NSString *savedMeters;
@end

@implementation RevivalController
- (NSTextField *)label:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    return label;
}
- (NSStackView *)row:(NSView *)a with:(NSView *)b {
    NSStackView *row = [NSStackView stackViewWithViews:@[a,b]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.spacing = 16;
    [a.widthAnchor constraintEqualToConstant:150].active = YES;
    [b.widthAnchor constraintEqualToConstant:245].active = YES;
    return row;
}
- (void)menus {
    NSMenu *bar = [NSMenu new];
    NSMenuItem *appItem = [NSMenuItem new];
    [bar addItem:appItem];
    NSMenu *appMenu = [NSMenu new];
    [appMenu addItemWithTitle:@"À propos de TonePort Revival" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:NSMenuItem.separatorItem];
    [appMenu addItemWithTitle:@"Masquer TonePort Revival" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:@"Quitter TonePort Revival" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    NSMenuItem *windowItem = [[NSMenuItem alloc] initWithTitle:@"Fenêtre" action:nil keyEquivalent:@""];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Fenêtre"];
    [windowMenu addItemWithTitle:@"Réduire" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    NSMenuItem *show = [windowMenu addItemWithTitle:@"TonePort Revival" action:@selector(showWindow:) keyEquivalent:@"0"];
    show.target = self;
    windowItem.submenu = windowMenu;
    [bar addItem:windowItem];
    NSApp.mainMenu = bar;
    NSApp.windowsMenu = windowMenu;
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self menus];
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,490,510)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"TonePort Revival";
    self.window.releasedWhenClosed = NO;
    self.window.contentView.wantsLayer = YES;
    NSTextField *title = [self label:@"TonePort UX2" size:27 weight:NSFontWeightSemibold];
    self.statusLabel = [self label:@"Connexion…" size:15 weight:NSFontWeightMedium];
    self.detailLabel = [NSTextField wrappingLabelWithString:@"Recherche de votre interface audio."];
    self.detailLabel.textColor = NSColor.secondaryLabelColor;
    self.sourcePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *sourceNames = @[@"Microphone", @"Instrument", @"Ligne", @"Instrument + micro"];
    NSArray *sourceKeys = @[@"mic", @"instrument", @"line", @"inst-mic"];
    for (NSUInteger i=0; i<sourceNames.count; i++) {
        [self.sourcePopup addItemWithTitle:sourceNames[i]];
        self.sourcePopup.lastItem.representedObject = sourceKeys[i];
    }
    self.sourcePopup.target = self; self.sourcePopup.action = @selector(changeSource:);
    self.sourcePopup.accessibilityLabel = @"Source d’entrée audio";
    self.meterPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *meterNames = @[@"Entrée", @"Sortie", @"Éteints"];
    NSArray *meterKeys = @[@"input", @"output", @"off"];
    for (NSUInteger i=0; i<meterNames.count; i++) {
        [self.meterPopup addItemWithTitle:meterNames[i]];
        self.meterPopup.lastItem.representedObject = meterKeys[i];
    }
    self.meterPopup.target = self; self.meterPopup.action = @selector(changeMeters:);
    self.meterPopup.accessibilityLabel = @"Signal affiché par les vu-mètres physiques";
    [self.sourcePopup selectItem:nil]; [self.meterPopup selectItem:nil];
    self.sourcePopup.enabled = NO; self.meterPopup.enabled = NO;
    self.leftLevel = [self level:@"Niveau d’entrée gauche"];
    self.rightLevel = [self level:@"Niveau d’entrée droit"];
    NSStackView *levels = [NSStackView stackViewWithViews:@[self.leftLevel,self.rightLevel]];
    levels.orientation = NSUserInterfaceLayoutOrientationVertical;
    levels.spacing = 5;
    self.errorLabel = [NSTextField wrappingLabelWithString:@""];
    self.errorLabel.textColor = NSColor.secondaryLabelColor;
    self.errorLabel.font = [NSFont systemFontOfSize:12];
    NSButton *audio = [NSButton buttonWithTitle:@"Ouvrir Configuration audio et MIDI" target:self action:@selector(openAudio:)];
    NSStackView *stack = [NSStackView stackViewWithViews:@[title,self.statusLabel,self.detailLabel,
        [self row:[self label:@"Entrée" size:13 weight:NSFontWeightRegular] with:self.sourcePopup],
        [self row:[self label:@"Vu-mètres de la carte" size:13 weight:NSFontWeightRegular] with:self.meterPopup],
        [self row:[self label:@"Niveau d’entrée" size:13 weight:NSFontWeightRegular] with:levels],
        self.errorLabel,audio]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 19;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.window.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.window.contentView.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:self.window.contentView.trailingAnchor constant:-32],
        [stack.topAnchor constraintEqualToAnchor:self.window.contentView.topAnchor constant:28],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.window.contentView.bottomAnchor constant:-24],
        [self.detailLabel.widthAnchor constraintEqualToConstant:426],
        [self.errorLabel.widthAnchor constraintEqualToConstant:426]]];
    [self.window center];
    [self showWindow:nil];
    [self poll];
    __weak RevivalController *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        (void)timer; [weakSelf poll];
    }];
}
- (NSLevelIndicator *)level:(NSString *)name {
    NSLevelIndicator *level = [[NSLevelIndicator alloc] initWithFrame:NSMakeRect(0,0,245,14)];
    level.levelIndicatorStyle = NSLevelIndicatorStyleContinuousCapacity;
    level.minValue = -60; level.maxValue = 0;
    level.warningValue = -6; level.criticalValue = -1;
    level.doubleValue = -60;
    level.editable = NO;
    level.accessibilityLabel = name;
    [level.widthAnchor constraintEqualToConstant:245].active = YES;
    [level.heightAnchor constraintEqualToConstant:14].active = YES;
    return level;
}
- (void)showWindow:(id)sender {
    (void)sender;
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    (void)app; if (!visible) [self showWindow:nil]; return YES;
}
- (void)openAudio:(id)sender {
    (void)sender;
    NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.audio.AudioMIDISetup"];
    if (url) [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:NSWorkspaceOpenConfiguration.configuration completionHandler:nil];
    else self.errorLabel.stringValue = @"Configuration audio et MIDI est introuvable dans les applications macOS.";
}
- (void)select:(NSPopUpButton *)popup key:(NSString *)key {
    for (NSMenuItem *item in popup.itemArray) {
        if ([item.representedObject isEqual:key]) { [popup selectItem:item]; return; }
    }
}
- (void)restoreControls {
    [self select:self.sourcePopup key:self.savedSource];
    [self select:self.meterPopup key:self.savedMeters];
    self.sourcePopup.enabled = self.available && !self.pending;
    self.meterPopup.enabled = self.available && !self.pending;
}
- (void)unavailable {
    self.available = NO;
    self.statusLabel.stringValue = @"Service indisponible";
    self.statusLabel.textColor = NSColor.labelColor;
    self.detailLabel.stringValue = @"Installez TonePort Revival avec son paquet d’installation, puis laissez cette fenêtre ouverte. La connexion reprendra automatiquement.";
    self.leftLevel.doubleValue = -60; self.rightLevel.doubleValue = -60;
    [self restoreControls];
}
- (void)connect {
    if (self.connection) return;
    self.connection = xpc_connection_create_mach_service("io.toneport.revival.service", dispatch_get_main_queue(), XPC_CONNECTION_MACH_SERVICE_PRIVILEGED);
    __weak RevivalController *weakSelf = self;
    xpc_connection_set_event_handler(self.connection, ^(xpc_object_t event) {
        RevivalController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (xpc_get_type(event) == XPC_TYPE_ERROR) {
            [strongSelf unavailable];
            if (event == XPC_ERROR_CONNECTION_INVALID) strongSelf.connection = nil;
        }
    });
    xpc_connection_resume(self.connection);
}
- (NSString *)string:(xpc_object_t)reply key:(const char *)key {
    const char *value = xpc_dictionary_get_string(reply,key);
    return value ? [NSString stringWithUTF8String:value] : nil;
}
- (void)applyStatus:(xpc_object_t)reply settings:(BOOL)settings {
    self.available = YES;
    BOOL connected = xpc_dictionary_get_bool(reply,"connected");
    NSString *state = [self string:reply key:"state"];
    NSString *serviceMessage = [self string:reply key:"message"] ?: @"";
    self.statusLabel.toolTip = serviceMessage;
    self.detailLabel.toolTip = serviceMessage;
    self.statusLabel.textColor = NSColor.labelColor;
    if ([state isEqual:@"settings-error"]) {
        self.statusLabel.stringValue = @"Réglages à restaurer";
        self.statusLabel.textColor = NSColor.systemOrangeColor;
        self.detailLabel.stringValue = @"Les réglages enregistrés ne peuvent pas être lus. Sélectionnez à nouveau votre entrée ci-dessous pour enregistrer une configuration et démarrer la carte.";
    } else if ([state isEqual:@"error"] || [state isEqual:@"stopped"]) {
        self.statusLabel.stringValue = @"Service audio arrêté";
        self.statusLabel.textColor = NSColor.systemOrangeColor;
        self.detailLabel.stringValue = [serviceMessage hasPrefix:@"Le moteur"] ? serviceMessage :
            @"La communication audio n’a pas pu continuer. Débranchez la carte, puis redémarrez le Mac avant de la reconnecter.";
    } else if ([state isEqual:@"reconnecting"]) {
        self.statusLabel.stringValue = @"Reconnexion en cours…";
        self.detailLabel.stringValue = @"La communication avec la carte a été interrompue. Le service essaie de la reconnecter avec vos réglages.";
    } else if (connected) {
        self.statusLabel.stringValue = @"●  TonePort UX2 connectée";
        self.statusLabel.textColor = NSColor.systemGreenColor;
        self.detailLabel.stringValue = [serviceMessage containsString:@"meter control unavailable"] ?
            @"L’audio fonctionne, mais les vu-mètres physiques ne répondent pas. Rebranchez la carte pour réessayer." :
            @"Entrée et sortie stéréo à 44,1 kHz. Vos réglages sont conservés pour la prochaine connexion.";
    } else if ([serviceMessage hasPrefix:@"Multiple TonePort"]) {
        self.statusLabel.stringValue = @"Plusieurs cartes détectées";
        self.detailLabel.stringValue = @"Laissez uniquement la TonePort UX2 que vous souhaitez utiliser branchée en USB.";
    } else if ([state isEqual:@"starting"] || [state isEqual:@"connecting"]) {
        self.statusLabel.stringValue = @"Connexion à la TonePort UX2…";
        self.detailLabel.stringValue = @"La carte démarre avec vos réglages enregistrés.";
    } else {
        self.statusLabel.stringValue = @"En attente de la TonePort UX2";
        self.detailLabel.stringValue = @"Branchez la carte en USB. Vous pouvez préparer vos réglages pendant qu’elle est déconnectée.";
    }
    if (settings) {
        NSString *source = [self string:reply key:"source"];
        NSString *meters = [self string:reply key:"meterSource"];
        if (source) self.savedSource = source;
        if (meters) self.savedMeters = meters;
    }
    double left = xpc_dictionary_get_double(reply,"inputPeakLeft");
    double right = xpc_dictionary_get_double(reply,"inputPeakRight");
    self.leftLevel.doubleValue = connected && isfinite(left) && left > 0 ? fmax(-60,fmin(0,20*log10(left))) : -60;
    self.rightLevel.doubleValue = connected && isfinite(right) && right > 0 ? fmax(-60,fmin(0,20*log10(right))) : -60;
    if (!self.pending) [self restoreControls];
}
- (void)request:(xpc_object_t)request mutation:(BOOL)mutation {
    [self connect];
    NSUInteger seq = ++self.sequence;
    xpc_connection_send_message_with_reply(self.connection,request,dispatch_get_main_queue(),^(xpc_object_t reply) {
        if (mutation) self.pending = NO; else self.statusOutstanding = NO;
        if (xpc_get_type(reply) != XPC_TYPE_DICTIONARY) {
            [self unavailable];
            if (mutation) self.errorLabel.stringValue = @"Modification non confirmée. Vos réglages seront relus à la reconnexion.";
            return;
        }
        if (!xpc_dictionary_get_bool(reply,"ok")) {
            if (mutation) self.errorLabel.stringValue = @"Le réglage n’a pas pu être enregistré. Réessayez lorsque la carte est disponible.";
            [self restoreControls];
            return;
        }
        if (seq < self.appliedSequence) return;
        self.appliedSequence = seq;
        [self applyStatus:reply settings:!self.pending];
        if (mutation) self.errorLabel.stringValue = @"Réglage enregistré.";
    });
}
- (void)poll {
    if (self.statusOutstanding || self.pending) return;
    self.statusOutstanding = YES;
    xpc_object_t request = xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_string(request,"op","status");
    [self request:request mutation:NO];
}
- (void)changeKey:(const char *)key value:(NSString *)value {
    if (self.pending || !self.available || !value) { [self restoreControls]; return; }
    self.pending = YES;
    self.sourcePopup.enabled = NO; self.meterPopup.enabled = NO;
    self.errorLabel.stringValue = @"Enregistrement…";
    xpc_object_t request = xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_string(request,"op","set-settings");
    xpc_dictionary_set_string(request,key,value.UTF8String);
    [self request:request mutation:YES];
}
- (void)changeSource:(id)sender {
    (void)sender; [self changeKey:"source" value:self.sourcePopup.selectedItem.representedObject];
}
- (void)changeMeters:(id)sender {
    (void)sender; [self changeKey:"meterSource" value:self.meterPopup.selectedItem.representedObject];
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [self.timer invalidate];
    if (self.connection) xpc_connection_cancel(self.connection);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        RevivalController *controller = [RevivalController new];
        app.delegate = controller;
        [app run];
    }
    return 0;
}
