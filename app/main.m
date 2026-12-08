#import <Cocoa/Cocoa.h>
#import <xpc/xpc.h>
#import <math.h>

// A schematic of input groups and the software route, not a hardware control panel.
@interface UX2RoutingView : NSView
@property NSString *source;
@property NSString *mode;
@end
@implementation UX2RoutingView
- (BOOL)isFlipped { return YES; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityImageRole; }
- (void)text:(NSString *)text rect:(NSRect)rect size:(CGFloat)size color:(NSColor *)color {
    [text drawInRect:rect withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:NSFontWeightMedium],NSForegroundColorAttributeName:color}];
}
- (void)box:(NSRect)rect color:(NSColor *)color {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:10 yRadius:10] fill];
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    [self box:self.bounds color:NSColor.controlBackgroundColor];
    NSColor *accent=NSColor.controlAccentColor;
    [self text:@"TONEPORT UX2  /  ENTRÉES" rect:NSMakeRect(18,12,400,20) size:12 color:NSColor.secondaryLabelColor];
    NSArray *names=@[@"MICROPHONES",@"INSTRUMENT",@"LIGNE"];
    for (NSUInteger i=0;i<3;i++) {
        BOOL active=(i==0 && ([self.source isEqual:@"mic"] || [self.source isEqual:@"inst-mic"])) ||
            (i==1 && ([self.source isEqual:@"instrument"] || [self.source isEqual:@"inst-mic"])) ||
            (i==2 && [self.source isEqual:@"line"]);
        CGFloat x=18+i*200;
        [self box:NSMakeRect(x,40,190,62) color:active?[accent colorWithAlphaComponent:0.14]:NSColor.windowBackgroundColor];
        NSColor *ink=active?accent:NSColor.secondaryLabelColor;
        [self text:names[i] rect:NSMakeRect(x+10,47,170,18) size:11 color:ink];
        for (NSUInteger jack=0;jack<(i==1?1u:2u);jack++) {
            NSRect r=NSMakeRect(x+12+jack*30,72,17,17);
            [ink setStroke]; NSBezierPath *circle=[NSBezierPath bezierPathWithOvalInRect:r]; circle.lineWidth=2; [circle stroke];
            [ink setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r,6,6)] fill];
        }
        [self text:active?@"Sélectionnée":@"" rect:NSMakeRect(x+84,72,100,18) size:11 color:ink];
    }
    BOOL known=self.mode!=nil;
    NSArray *inputs=@[@"Canal USB 1",@"Canal USB 2"];
    NSArray *outputs=@[@"Mac · 1 / gauche",@"Mac · 2 / droite"];
    for (NSUInteger i=0;i<2;i++) {
        CGFloat y=130+i*48;
        [self box:NSMakeRect(18,y,172,32) color:NSColor.windowBackgroundColor];
        [self box:NSMakeRect(432,y,186,32) color:NSColor.windowBackgroundColor];
        [self text:inputs[i] rect:NSMakeRect(30,y+7,155,20) size:12 color:NSColor.labelColor];
        [self text:outputs[i] rect:NSMakeRect(444,y+7,170,20) size:12 color:NSColor.labelColor];
        if (known) {
            NSUInteger from=[self.mode isEqual:@"left-mono"]?0:[self.mode isEqual:@"right-mono"]?1:[self.mode isEqual:@"swap"]?1-i:i;
            CGFloat startY=146+from*48, endY=y+16;
            [accent setStroke];
            NSBezierPath *wire=[NSBezierPath bezierPath]; wire.lineWidth=2;
            [wire moveToPoint:NSMakePoint(190,startY)];
            [wire curveToPoint:NSMakePoint(428,endY) controlPoint1:NSMakePoint(280,startY) controlPoint2:NSMakePoint(340,endY)];
            [wire stroke];
            NSBezierPath *arrow=[NSBezierPath bezierPath];
            [arrow moveToPoint:NSMakePoint(422,endY-4)]; [arrow lineToPoint:NSMakePoint(428,endY)]; [arrow lineToPoint:NSMakePoint(422,endY+4)]; [arrow stroke];
        }
    }
    if (!known) [self text:@"Routage en attente" rect:NSMakeRect(245,158,170,20) size:12 color:NSColor.secondaryLabelColor];
}
@end

@interface RevivalController : NSObject <NSApplicationDelegate>
@property NSWindow *window;
@property NSTextField *statusLabel;
@property NSTextField *detailLabel;
@property NSPopUpButton *sourcePopup;
@property NSPopUpButton *meterPopup;
@property NSPopUpButton *routingPopup;
@property NSTextField *routingHelp;
@property UX2RoutingView *routingView;
@property NSString *savedRouting;
@property BOOL routingSupported;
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
    [a.widthAnchor constraintEqualToConstant:180].active = YES;
    [b.widthAnchor constraintEqualToConstant:440].active = YES;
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
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,700,800)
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
    NSArray *sourceNames = @[@"Microphones", @"Instrument", @"Ligne", @"Instrument + micro"];
    NSArray *sourceKeys = @[@"mic", @"instrument", @"line", @"inst-mic"];
    for (NSUInteger i=0; i<sourceNames.count; i++) {
        [self.sourcePopup addItemWithTitle:sourceNames[i]];
        self.sourcePopup.lastItem.representedObject = sourceKeys[i];
    }
    self.sourcePopup.target = self; self.sourcePopup.action = @selector(changeSource:);
    self.sourcePopup.accessibilityLabel = @"Source d’entrée audio";
    self.routingView = [[UX2RoutingView alloc] initWithFrame:NSZeroRect];
    self.routingView.accessibilityLabel = @"Schéma des entrées de la TonePort UX2. Routage en attente.";
    [self.routingView.widthAnchor constraintEqualToConstant:636].active = YES;
    [self.routingView.heightAnchor constraintEqualToConstant:224].active = YES;
    self.routingPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *routingNames = @[@"Stéréo · 1 → gauche, 2 → droite", @"Mono · canal 1 → gauche + droite", @"Mono · canal 2 → gauche + droite", @"Inverser · 2 → gauche, 1 → droite"];
    NSArray *routingKeys = @[@"stereo", @"left-mono", @"right-mono", @"swap"];
    for (NSUInteger i=0; i<routingNames.count; i++) {
        [self.routingPopup addItemWithTitle:routingNames[i]];
        self.routingPopup.lastItem.representedObject = routingKeys[i];
    }
    self.routingPopup.target = self; self.routingPopup.action = @selector(changeRouting:);
    self.routingPopup.accessibilityLabel = @"Routage des canaux d’entrée vers le Mac";
    [self.routingPopup selectItem:nil]; self.routingPopup.enabled = NO;
    self.routingHelp = [NSTextField wrappingLabelWithString:@"Les deux canaux reçus de la carte peuvent rester séparés ou être dupliqués vers gauche et droite."];
    self.routingHelp.font = [NSFont systemFontOfSize:12];
    self.routingHelp.textColor = NSColor.secondaryLabelColor;
    [self.routingHelp.widthAnchor constraintEqualToConstant:636].active = YES;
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
    NSTextField *hardwareNote = [NSTextField wrappingLabelWithString:@"Gain et alimentation +48 V : utilisez les commandes physiques de la carte."];
    hardwareNote.font = [NSFont systemFontOfSize:11];
    hardwareNote.textColor = NSColor.secondaryLabelColor;
    [hardwareNote.widthAnchor constraintEqualToConstant:636].active = YES;
    NSStackView *stack = [NSStackView stackViewWithViews:@[title,self.statusLabel,self.detailLabel,self.routingView,
        [self row:[self label:@"Entrée" size:13 weight:NSFontWeightRegular] with:self.sourcePopup],
        [self row:[self label:@"Vers le Mac" size:13 weight:NSFontWeightRegular] with:self.routingPopup],
        self.routingHelp,
        [self row:[self label:@"Vu-mètres de la carte" size:13 weight:NSFontWeightRegular] with:self.meterPopup],
        [self row:[self label:@"Niveaux Mac · G puis D" size:13 weight:NSFontWeightRegular] with:levels],
        self.errorLabel,audio,hardwareNote]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.window.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.window.contentView.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:self.window.contentView.trailingAnchor constant:-32],
        [stack.topAnchor constraintEqualToAnchor:self.window.contentView.topAnchor constant:28],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.window.contentView.bottomAnchor constant:-24],
        [self.detailLabel.widthAnchor constraintEqualToConstant:636],
        [self.errorLabel.widthAnchor constraintEqualToConstant:636]]];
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
    [level.widthAnchor constraintEqualToConstant:440].active = YES;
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
    [self select:self.routingPopup key:self.savedRouting];
    if (!self.routingSupported) [self.routingPopup selectItem:nil];
    self.routingPopup.enabled = self.available && self.routingSupported && !self.pending;
    self.routingView.source = self.savedSource;
    self.routingView.mode = self.routingSupported ? self.savedRouting : nil;
    self.routingView.needsDisplay = YES;
    NSString *route = self.routingPopup.selectedItem.title ?: @"Routage indisponible";
    self.routingView.accessibilityLabel = [NSString stringWithFormat:@"Schéma de la TonePort UX2. Entrée : %@. %@.", self.sourcePopup.selectedItem.title ?: @"en attente", route];
    if (self.available && !self.routingSupported) {
        self.routingHelp.stringValue = @"Mettez à jour le service avec le nouvel installateur pour activer le routage des canaux.";
    } else if ([self.savedRouting isEqual:@"left-mono"] || [self.savedRouting isEqual:@"right-mono"]) {
        self.routingHelp.stringValue = @"Le même signal mono est envoyé à gauche et à droite : ce n’est pas une prise stéréo. Ce choix est mémorisé avec votre source.";
    } else {
        self.routingHelp.stringValue = @"Pour un seul micro, choisissez le canal qui reçoit son signal, puis dupliquez-le vers gauche + droite. La correspondance avec les prises est à vérifier à l’écoute.";
    }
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
        NSString *routing = [self string:reply key:"channelMode"];
        self.routingSupported = [@[@"stereo",@"left-mono",@"right-mono",@"swap"] containsObject:routing ?: @""];
        self.savedRouting = self.routingSupported ? routing : nil;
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
    self.sourcePopup.enabled = NO; self.meterPopup.enabled = NO; self.routingPopup.enabled = NO;
    self.errorLabel.stringValue = @"Enregistrement…";
    xpc_object_t request = xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_string(request,"op","set-settings");
    xpc_dictionary_set_string(request,key,value.UTF8String);
    [self request:request mutation:YES];
}
- (void)changeSource:(id)sender {
    (void)sender; [self changeKey:"source" value:self.sourcePopup.selectedItem.representedObject];
}
- (void)changeRouting:(id)sender {
    (void)sender;
    if (!self.routingSupported) { [self restoreControls]; return; }
    [self changeKey:"channelMode" value:self.routingPopup.selectedItem.representedObject];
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
