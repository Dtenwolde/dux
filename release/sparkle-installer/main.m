// What Sparkle's installer does with an update, run without Sparkle's launchd job: the classes
// of the Sparkle version the app is built with (the package checkout, compiled as they are by
// release/sparkle-installer/build.sh, with the flags of Sparkle's own configuration) are given a
// host bundle and a folder with an unpacked update, exactly as Autoupdate gives them
// (Autoupdate/AppInstaller.m: +[SUInstaller installerForHost:...], then the three steps of
// SUInstallerProtocol), and say where they found the update and where they put it.
//
//   sparkle-installer <host.app> <folder with the unpacked update>
//
// Why not Sparkle itself: its installer is started by launchd, not by the app, so it does not
// have the app's environment; it keeps its files in the account's ~/Library/Caches whatever
// HOME says. A check that must stay inside a scratch folder cannot let it run. What is left out
// with it: the download, the check of the archive's signature (release/verify-ed-signature.swift
// does that one) and the relaunch.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "SUHost.h"
#import "SUInstaller.h"
#import "SUInstallerProtocol.h"
#import "SPUInstallationType.h"

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: sparkle-installer <host.app> <folder with the unpacked update>\n");
            return 2;
        }
        // SUHost opens the host's preferences by its bundle identifier, which are the account's
        // whatever HOME says. Nothing here reads a preference: there are none to open.
        Method suite = class_getInstanceMethod([NSUserDefaults class], @selector(initWithSuiteName:));
        method_setImplementation(suite, imp_implementationWithBlock(^id(id me, NSString *name) { (void)me; (void)name; return nil; }));

        NSString *hostPath = [[NSString stringWithUTF8String:argv[1]] stringByStandardizingPath];
        NSString *updateFolder = [[NSString stringWithUTF8String:argv[2]] stringByStandardizingPath];
        NSBundle *bundle = [NSBundle bundleWithPath:hostPath];
        if (bundle == nil || bundle.bundleIdentifier == nil) {
            fprintf(stderr, "error: %s is not a bundle\n", argv[1]);
            return 2;
        }
        SUHost *host = [[SUHost alloc] initWithBundle:bundle];
        printf("normalizing the installed name: %s\n", SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME ? "compiled in" : "compiled out");
        printf("host: %s (%s, CFBundleName %s, build %s)\n", host.bundlePath.lastPathComponent.UTF8String, bundle.bundleIdentifier.UTF8String,
               host.name.UTF8String, host.version.UTF8String);
#if SPARKLE_BUILD_PACKAGE_SUPPORT
        BOOL isPackage = NO, isGuided = NO;
        NSString *source = [SUInstaller installSourcePathInUpdateFolder:updateFolder forHost:host isPackage:&isPackage isGuided:&isGuided];
#else
        NSString *source = [SUInstaller installSourcePathInUpdateFolder:updateFolder forHost:host];
#endif
        printf("update found: %s\n", source != nil ? source.lastPathComponent.UTF8String : "none");

        NSError *error = nil;
        id<SUInstallerProtocol> installer = [SUInstaller installerForHost:host expectedInstallationType:SPUInstallationTypeApplication
                                                           updateDirectory:updateFolder connectionCodeSigningValidationSkipped:NO
                                                             homeDirectory:NSHomeDirectory() userName:NSUserName() error:&error];
        if (installer == nil) {
            fprintf(stderr, "error: no installer: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }
        NSString *installationPath = [(NSObject *)installer valueForKey:@"_installationPath"];
        printf("installation path: %s\n", installationPath.UTF8String);
        if (![installer performInitialInstallation:&error]) {
            fprintf(stderr, "error: the first step failed: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }
        if (![installer performFinalInstallationProgressBlock:nil error:&error]) {
            fprintf(stderr, "error: the installation failed: %s\n", error.localizedDescription.UTF8String);
            [(NSObject *)installer performSelector:NSSelectorFromString(@"performCleanup")];
            return 1;
        }
        [(NSObject *)installer performSelector:NSSelectorFromString(@"performCleanup")];
        printf("installed at: %s\n", installationPath.UTF8String);
        // What the progress agent would open afterwards (InstallerProgressAppController.m, -relaunchApplication):
        // the normalized path when there is one, else the old host's path.
        printf("would relaunch: %s\n", (SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME ? installationPath : host.bundlePath).UTF8String);
    }
    return 0;
}
