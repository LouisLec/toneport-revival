#import <Cocoa/Cocoa.h>
#import <xpc/xpc.h>
#import <math.h>

#import "UX2Views.h"
#import "Localization.h"

@interface UX2DocumentView : NSView
@end
@implementation UX2DocumentView
- (BOOL)isFlipped { return YES; }
@end

// System colors are resolved during drawing, including appearance changes.
@interface UX2InspectorView : NSView
@end
@implementation UX2InspectorView
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSBezierPath *path=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.5,0.5) xRadius:16 yRadius:16];
    [NSColor.controlBackgroundColor setFill]; [path fill];
    [[NSColor.separatorColor colorWithAlphaComponent:0.18] setStroke]; path.lineWidth=1; [path stroke];
}
@end

@interface RevivalController : NSObject <NSApplicationDelegate, NSToolbarDelegate>
@property NSWindow *window;
@property NSTextField *statusLabel;
@property NSTextField *detailLabel;
@property NSPopUpButton *sourcePopup;
@property NSPopUpButton *meterPopup;
@property NSPopUpButton *routingPopup;
@property NSTextField *routingHelp;
@property UX2RoutingView *routingView;
@property UX2DeviceView *deviceView;
@property NSSegmentedControl *faceSelector;
@property NSTimeInterval lastPollTime;
@property NSString *savedRouting;
@property BOOL routingSupported;
@property UX2LevelView *leftLevel;
@property UX2LevelView *rightLevel;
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
- (NSTextField *)note:(NSString *)text {
    NSTextField *label=[NSTextField wrappingLabelWithString:text];
    label.font=[NSFont systemFontOfSize:12];
    label.textColor=NSColor.secondaryLabelColor;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return label;
}
- (NSStackView *)vertical:(NSArray<NSView *> *)views spacing:(CGFloat)spacing {
    NSStackView *stack=[NSStackView stackViewWithViews:views];
    stack.orientation=NSUserInterfaceLayoutOrientationVertical;
    stack.alignment=NSLayoutAttributeLeading; stack.spacing=spacing;
    for (NSView *view in views) [view.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    return stack;
}
- (NSBox *)separator {
    NSBox *line=[NSBox new]; line.boxType=NSBoxSeparator; return line;
}
- (NSView *)inspector:(NSView *)content {
    NSView *panel=[UX2InspectorView new];
    content.translatesAutoresizingMaskIntoConstraints=NO; [panel addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:20],
        [content.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-20],
        [content.topAnchor constraintEqualToAnchor:panel.topAnchor constant:20],
        [content.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-20]]];
    return panel;
}
- (NSView *)glassNavigation:(NSView *)content {
    NSView *container;
    if (@available(macOS 26.0,*)) {
        if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) {
            NSGlassEffectView *glass=[NSGlassEffectView new];
            glass.style=NSGlassEffectViewStyleRegular; glass.cornerRadius=19;
            NSView *host=[NSView new]; glass.contentView=host;
            content.translatesAutoresizingMaskIntoConstraints=NO; [host addSubview:content];
            [NSLayoutConstraint activateConstraints:@[
                [content.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
                [content.centerYAnchor constraintEqualToAnchor:host.centerYAnchor]]];
            container=glass;
        }
    }
    if (!container) {
        NSVisualEffectView *material=[NSVisualEffectView new];
        material.material=NSVisualEffectMaterialTitlebar;
        material.blendingMode=NSVisualEffectBlendingModeWithinWindow;
        material.state=NSVisualEffectStateFollowsWindowActiveState;
        material.wantsLayer=YES; material.layer.cornerRadius=19; material.layer.masksToBounds=YES;
        if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) {
            material.material=NSVisualEffectMaterialWindowBackground;
        }
        content.translatesAutoresizingMaskIntoConstraints=NO; [material addSubview:content];
        [NSLayoutConstraint activateConstraints:@[
            [content.centerXAnchor constraintEqualToAnchor:material.centerXAnchor],
            [content.centerYAnchor constraintEqualToAnchor:material.centerYAnchor]]];
        container=material;
    }
    [container.widthAnchor constraintEqualToConstant:220].active=YES;
    [container.heightAnchor constraintEqualToConstant:38].active=YES;
    return container;
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    (void)toolbar; return @[NSToolbarFlexibleSpaceItemIdentifier,@"audio-midi"];
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarAllowedItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)inserted {
    (void)toolbar; (void)inserted;
    NSToolbarItem *item=[[NSToolbarItem alloc] initWithItemIdentifier:identifier];
    item.label=UX2L(@"Audio et MIDI"); item.paletteLabel=UX2L(@"Configuration audio et MIDI");
    item.toolTip=UX2L(@"Ouvrir Configuration audio et MIDI");
    item.image=[NSImage imageWithSystemSymbolName:@"slider.horizontal.3" accessibilityDescription:UX2L(@"Configuration audio et MIDI")];
    item.target=self; item.action=@selector(openAudio:);
    return item;
}
- (void)menus {
    NSMenu *bar = [NSMenu new];
    NSMenuItem *appItem = [NSMenuItem new];
    [bar addItem:appItem];
    NSMenu *appMenu = [NSMenu new];
    [appMenu addItemWithTitle:UX2L(@"À propos de TonePort Revival") action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:NSMenuItem.separatorItem];
    [appMenu addItemWithTitle:UX2L(@"Masquer TonePort Revival") action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:UX2L(@"Quitter TonePort Revival") action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    NSMenuItem *windowItem = [[NSMenuItem alloc] initWithTitle:UX2L(@"Fenêtre") action:nil keyEquivalent:@""];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:UX2L(@"Fenêtre")];
    [windowMenu addItemWithTitle:UX2L(@"Réduire") action:@selector(performMiniaturize:) keyEquivalent:@"m"];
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
    self.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1060,820)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title=@"TonePort Revival";
    self.window.subtitle=UX2L(@"Interface audio");
    self.window.releasedWhenClosed=NO;
    self.window.contentMinSize=NSMakeSize(1000,700);
    self.window.toolbarStyle=NSWindowToolbarStyleUnified;
    NSToolbar *toolbar=[[NSToolbar alloc] initWithIdentifier:@"TonePortToolbar"];
    toolbar.delegate=self; toolbar.displayMode=NSToolbarDisplayModeIconOnly;
    toolbar.allowsUserCustomization=NO; self.window.toolbar=toolbar;

    self.statusLabel=[self label:UX2L(@"Connexion…") size:12 weight:NSFontWeightMedium];
    self.detailLabel=[self note:UX2L(@"Recherche de votre interface audio.")];
    NSTextField *title=[self label:@"TonePort UX2" size:28 weight:NSFontWeightBold];
    NSStackView *heading=[NSStackView stackViewWithViews:@[title,self.statusLabel]];
    heading.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment=NSLayoutAttributeCenterY; heading.distribution=NSStackViewDistributionEqualSpacing;
    NSStackView *header=[self vertical:@[heading,self.detailLabel] spacing:7];

    self.faceSelector=[NSSegmentedControl segmentedControlWithLabels:@[UX2L(@"Façade"),UX2L(@"Arrière")] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeFace:)];
    self.faceSelector.segmentStyle=NSSegmentStyleRounded;
    self.faceSelector.selectedSegment=0;
    self.faceSelector.accessibilityLabel=UX2L(@"Vue des prises de la TonePort");
    [self.faceSelector setWidth:92 forSegment:0]; [self.faceSelector setWidth:92 forSegment:1];
    NSView *navigation=[self glassNavigation:self.faceSelector];
    NSStackView *deviceHeading=[NSStackView stackViewWithViews:@[[self label:UX2L(@"Votre interface") size:15 weight:NSFontWeightSemibold],navigation]];
    deviceHeading.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    deviceHeading.alignment=NSLayoutAttributeCenterY;
    deviceHeading.distribution=NSStackViewDistributionEqualSpacing;
    self.deviceView=[[UX2DeviceView alloc] initWithFrame:NSZeroRect];
    [self.deviceView.heightAnchor constraintEqualToConstant:330].active=YES;
    self.routingView=[[UX2RoutingView alloc] initWithFrame:NSZeroRect];
    self.routingView.accessibilityLabel=UX2L(@"Chemin du signal vers le Mac. Routage en attente.");
    [self.routingView.heightAnchor constraintEqualToConstant:110].active=YES;
    NSTextField *deviceHelp=[self note:UX2L(@"Façade : microphones et instrument. Arrière : entrées ligne et sorties. Gain et +48 V se règlent sur la carte.")];
    NSStackView *left=[self vertical:@[deviceHeading,self.deviceView,deviceHelp,[self separator],
        [self label:UX2L(@"Vers le Mac") size:15 weight:NSFontWeightSemibold],self.routingView,
        [self separator],[self label:UX2L(@"Écoute") size:15 weight:NSFontWeightSemibold],
        [self note:UX2L(@"Le casque et les sorties Analog Out diffusent le même son stéréo. Leurs volumes se règlent séparément sur la carte.")],
        [self note:UX2L(@"Pour entendre votre micro, activez l’écoute de la piste dans votre logiciel audio.")]] spacing:12];
    [left.widthAnchor constraintEqualToConstant:600].active=YES;

    self.sourcePopup=[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *sourceNames=@[UX2L(@"Microphones · XLR en façade"),UX2L(@"Instrument · Norm / Pad"),UX2L(@"Ligne · entrées arrière"),UX2L(@"Instrument + micro")];
    NSArray *sourceKeys=@[@"mic",@"instrument",@"line",@"inst-mic"];
    for (NSUInteger i=0;i<sourceNames.count;i++) {
        [self.sourcePopup addItemWithTitle:sourceNames[i]];
        self.sourcePopup.lastItem.representedObject=sourceKeys[i];
    }
    self.sourcePopup.target=self; self.sourcePopup.action=@selector(changeSource:);
    self.sourcePopup.accessibilityLabel=UX2L(@"Source d’entrée audio");
    self.routingPopup=[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *routingNames=@[UX2L(@"Séparés · 1 gauche, 2 droite"),UX2L(@"Mono · canal 1 des deux côtés"),UX2L(@"Mono · canal 2 des deux côtés"),UX2L(@"Inversés · 2 gauche, 1 droite")];
    NSArray *routingKeys=@[@"stereo",@"left-mono",@"right-mono",@"swap"];
    for (NSUInteger i=0;i<routingNames.count;i++) {
        [self.routingPopup addItemWithTitle:routingNames[i]];
        self.routingPopup.lastItem.representedObject=routingKeys[i];
    }
    self.routingPopup.target=self; self.routingPopup.action=@selector(changeRouting:);
    self.routingPopup.accessibilityLabel=UX2L(@"Répartition des canaux vers le Mac");
    self.routingHelp=[self note:UX2L(@"Choisissez comment répartir les deux canaux reçus de la carte.")];
    self.meterPopup=[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSArray *meterNames=@[UX2L(@"Niveau d’entrée"),UX2L(@"Niveau de sortie"),UX2L(@"Éteints")];
    NSArray *meterKeys=@[@"input",@"output",@"off"];
    for (NSUInteger i=0;i<meterNames.count;i++) {
        [self.meterPopup addItemWithTitle:meterNames[i]];
        self.meterPopup.lastItem.representedObject=meterKeys[i];
    }
    self.meterPopup.target=self; self.meterPopup.action=@selector(changeMeters:);
    self.meterPopup.accessibilityLabel=UX2L(@"Signal des aiguilles physiques");
    for (NSPopUpButton *popup in @[self.sourcePopup,self.routingPopup,self.meterPopup]) {
        [popup selectItem:nil]; popup.enabled=NO;
        popup.controlSize=NSControlSizeRegular;
        [popup setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    self.leftLevel=[self level:UX2L(@"Gauche · 1")];
    self.rightLevel=[self level:UX2L(@"Droite · 2")];
    self.errorLabel=[self note:UX2L(@"Les réglages sont conservés pour la prochaine connexion.")];
    NSStackView *inspectorContent=[self vertical:@[
        [self label:UX2L(@"Configuration") size:17 weight:NSFontWeightSemibold],
        [self label:UX2L(@"Source d’entrée") size:12 weight:NSFontWeightMedium],self.sourcePopup,
        [self label:UX2L(@"Répartition") size:12 weight:NSFontWeightMedium],self.routingPopup,self.routingHelp,
        [self separator],[self label:UX2L(@"Niveaux reçus par le Mac") size:13 weight:NSFontWeightSemibold],
        self.leftLevel,self.rightLevel,
        [self separator],[self label:UX2L(@"Aiguilles physiques") size:12 weight:NSFontWeightMedium],self.meterPopup,
        [self separator],self.errorLabel] spacing:12];
    NSView *inspector=[self inspector:inspectorContent];
    [inspector.widthAnchor constraintGreaterThanOrEqualToConstant:272].active=YES;
    NSStackView *columns=[NSStackView stackViewWithViews:@[left,inspector]];
    columns.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    columns.alignment=NSLayoutAttributeTop; columns.spacing=24;
    [inspector.trailingAnchor constraintEqualToAnchor:columns.trailingAnchor].active=YES;
    [inspector setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *content=[self vertical:@[header,columns] spacing:24];
    UX2DocumentView *document=[UX2DocumentView new];
    NSScrollView *scroll=[NSScrollView new];
    scroll.hasVerticalScroller=YES; scroll.autohidesScrollers=YES; scroll.drawsBackground=NO;
    scroll.documentView=document;
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    document.translatesAutoresizingMaskIntoConstraints=NO;
    content.translatesAutoresizingMaskIntoConstraints=NO;
    [document addSubview:content]; [self.window.contentView addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.window.contentView.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.window.contentView.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.window.contentView.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.window.contentView.bottomAnchor],
        [document.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [content.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:24],
        [content.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-24],
        [content.topAnchor constraintEqualToAnchor:document.topAnchor constant:24],
        [content.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-24]]];
    [self.window center]; [self showWindow:nil]; [self poll];
    __weak RevivalController *weakSelf=self;
    self.timer=[NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        RevivalController *controller=weakSelf;
        if (!controller) return;
        NSTimeInterval now=NSDate.timeIntervalSinceReferenceDate;
        BOOL visible=controller.window.isVisible && !NSApp.isHidden && (controller.window.occlusionState & NSWindowOcclusionStateVisible);
        if (!visible && now-controller.lastPollTime<1) return;
        controller.lastPollTime=now; [controller poll];
    }];
}
- (UX2LevelView *)level:(NSString *)name {
    UX2LevelView *level=[[UX2LevelView alloc] initWithFrame:NSZeroRect];
    level.channelName=name; level.doubleValue=-60;
    level.accessibilityLabel=[NSString stringWithFormat:UX2L(@"Niveau d’entrée %@"),name];
    [level.heightAnchor constraintEqualToConstant:54].active=YES;
    return level;
}
- (void)changeFace:(id)sender {
    (void)sender;
    self.deviceView.rear=self.faceSelector.selectedSegment==1;
    self.deviceView.needsDisplay=YES;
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
    else self.errorLabel.stringValue = UX2L(@"Configuration audio et MIDI est introuvable dans les applications macOS.");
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
    self.deviceView.source = self.available ? self.savedSource : nil;
    self.deviceView.mode = self.routingSupported ? self.savedRouting : nil;
    self.deviceView.needsDisplay = YES;
    self.routingView.mode = self.routingSupported ? self.savedRouting : nil;
    self.routingView.needsDisplay = YES;
    NSString *route = self.routingPopup.selectedItem.title ?: UX2L(@"Routage indisponible");
    self.routingView.accessibilityLabel = [NSString stringWithFormat:UX2L(@"Schéma de la TonePort UX2. Entrée : %@. %@."), self.sourcePopup.selectedItem.title ?: UX2L(@"en attente"), route];
    if (self.available && !self.routingSupported) {
        self.routingHelp.stringValue = UX2L(@"Mettez à jour le service avec le nouvel installateur pour activer le routage des canaux.");
    } else if ([self.savedRouting isEqual:@"left-mono"] || [self.savedRouting isEqual:@"right-mono"]) {
        self.routingHelp.stringValue = UX2L(@"Le même signal mono est envoyé des deux côtés. Votre choix est mémorisé.");
    } else {
        self.routingHelp.stringValue = UX2L(@"Pour un seul micro, choisissez le canal qui reçoit sa voix, puis envoyez-le des deux côtés.");
    }
}
- (void)unavailable {
    self.available = NO;
    self.deviceView.connected = NO;
    self.statusLabel.stringValue = UX2L(@"Service indisponible");
    self.statusLabel.textColor = NSColor.labelColor;
    self.detailLabel.stringValue = UX2L(@"Installez TonePort Revival avec son paquet d’installation, puis laissez cette fenêtre ouverte. La connexion reprendra automatiquement.");
    self.leftLevel.doubleValue = -60; self.rightLevel.doubleValue = -60;
    self.deviceView.leftDB = -60; self.deviceView.rightDB = -60;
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
    self.deviceView.connected = connected;
    NSString *state = [self string:reply key:"state"];
    NSString *serviceMessage = [self string:reply key:"message"] ?: @"";
    self.statusLabel.toolTip = serviceMessage;
    self.detailLabel.toolTip = serviceMessage;
    self.statusLabel.textColor = NSColor.labelColor;
    if ([state isEqual:@"settings-error"]) {
        self.statusLabel.stringValue = UX2L(@"Réglages à restaurer");
        self.statusLabel.textColor = NSColor.systemOrangeColor;
        self.detailLabel.stringValue = UX2L(@"Les réglages enregistrés ne peuvent pas être lus. Sélectionnez à nouveau votre entrée ci-dessous pour enregistrer une configuration et démarrer la carte.");
    } else if ([state isEqual:@"error"] || [state isEqual:@"stopped"]) {
        self.statusLabel.stringValue = UX2L(@"Service audio arrêté");
        self.statusLabel.textColor = NSColor.systemOrangeColor;
        self.detailLabel.stringValue = [serviceMessage hasPrefix:@"Le moteur"] ? UX2L(@"Le moteur audio s’est arrêté. Relancez le service ou redémarrez le Mac.") :
            UX2L(@"La communication audio n’a pas pu continuer. Débranchez la carte, puis redémarrez le Mac avant de la reconnecter.");
    } else if ([state isEqual:@"reconnecting"]) {
        self.statusLabel.stringValue = UX2L(@"Reconnexion en cours…");
        self.detailLabel.stringValue = UX2L(@"La communication avec la carte a été interrompue. Le service essaie de la reconnecter avec vos réglages.");
    } else if (connected) {
        self.statusLabel.stringValue = UX2L(@"●  Connectée");
        self.statusLabel.textColor = NSColor.systemGreenColor;
        self.detailLabel.stringValue = [serviceMessage containsString:@"meter control unavailable"] ?
            UX2L(@"L’audio fonctionne, mais les vu-mètres physiques ne répondent pas. Rebranchez la carte pour réessayer.") :
            UX2L(@"44,1 kHz · 2 entrées / 2 sorties · Réglages mémorisés");
    } else if ([serviceMessage hasPrefix:@"Multiple TonePort"]) {
        self.statusLabel.stringValue = UX2L(@"Plusieurs cartes détectées");
        self.detailLabel.stringValue = UX2L(@"Laissez uniquement la TonePort UX2 que vous souhaitez utiliser branchée en USB.");
    } else if ([state isEqual:@"starting"] || [state isEqual:@"connecting"]) {
        self.statusLabel.stringValue = UX2L(@"Connexion à la TonePort UX2…");
        self.detailLabel.stringValue = UX2L(@"La carte démarre avec vos réglages enregistrés.");
    } else {
        self.statusLabel.stringValue = UX2L(@"En attente de la TonePort UX2");
        self.detailLabel.stringValue = UX2L(@"Branchez la carte en USB. Vous pouvez préparer vos réglages pendant qu’elle est déconnectée.");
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
    self.deviceView.leftDB = self.leftLevel.doubleValue;
    self.deviceView.rightDB = self.rightLevel.doubleValue;
    if (!self.pending) [self restoreControls];
}
- (void)request:(xpc_object_t)request mutation:(BOOL)mutation {
    [self connect];
    NSUInteger seq = ++self.sequence;
    xpc_connection_send_message_with_reply(self.connection,request,dispatch_get_main_queue(),^(xpc_object_t reply) {
        if (mutation) self.pending = NO; else self.statusOutstanding = NO;
        if (xpc_get_type(reply) != XPC_TYPE_DICTIONARY) {
            [self unavailable];
            if (mutation) self.errorLabel.stringValue = UX2L(@"Modification non confirmée. Vos réglages seront relus à la reconnexion.");
            return;
        }
        if (!xpc_dictionary_get_bool(reply,"ok")) {
            if (mutation) self.errorLabel.stringValue = UX2L(@"Le réglage n’a pas pu être enregistré. Réessayez lorsque la carte est disponible.");
            [self restoreControls];
            return;
        }
        if (seq < self.appliedSequence) return;
        self.appliedSequence = seq;
        [self applyStatus:reply settings:!self.pending];
        if (mutation) self.errorLabel.stringValue = UX2L(@"Réglage enregistré.");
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
    self.errorLabel.stringValue = UX2L(@"Enregistrement…");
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
