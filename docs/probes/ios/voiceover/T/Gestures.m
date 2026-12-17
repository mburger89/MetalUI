#import <XCTest/XCTest.h>
#import <objc/message.h>
#import "Bridge.h"
void multiTouch(int fingers, CGPoint from, CGPoint to, double dur, int taps, double gap) {
  Class P = NSClassFromString(@"XCPointerEventPath"), R = NSClassFromString(@"XCSynthesizedEventRecord");
  id rec = ((id(*)(id,SEL,id,NSInteger))objc_msgSend)([R alloc], NSSelectorFromString(@"initWithName:interfaceOrientation:"), @"m", 1);
  for (int f=0; f<fingers; f++) for (int t=0;t<taps;t++){ double b=t*gap; CGPoint a=CGPointMake(from.x+f*60,from.y), z=CGPointMake(to.x+f*60,to.y);
    id p=((id(*)(id,SEL,CGPoint,double))objc_msgSend)([P alloc], NSSelectorFromString(@"initForTouchAtPoint:offset:"), a, b);
    if (dur>0) for(int s=1;s<=10;s++) ((void(*)(id,SEL,CGPoint,double))objc_msgSend)(p,NSSelectorFromString(@"moveToPoint:atOffset:"),CGPointMake(a.x+(z.x-a.x)*s/10,a.y+(z.y-a.y)*s/10),b+dur*s/10);
    ((void(*)(id,SEL,double))objc_msgSend)(p,NSSelectorFromString(@"liftUpAtOffset:"),b+dur+0.03);
    ((void(*)(id,SEL,id))objc_msgSend)(rec,NSSelectorFromString(@"addPointerEventPath:"),p); }
  id syn=((id(*)(id,SEL))objc_msgSend)(XCUIDevice.sharedDevice,NSSelectorFromString(@"eventSynthesizer"));
  dispatch_semaphore_t sem=dispatch_semaphore_create(0);
  ((void(*)(id,SEL,id,id))objc_msgSend)(syn,NSSelectorFromString(@"synthesizeEvent:completion:"),rec,^(BOOL ok,NSError*e){ NSLog(@"3F SYN ok=%d %@",ok,e); dispatch_semaphore_signal(sem);});
  dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC)); }
