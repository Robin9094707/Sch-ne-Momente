#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
int main(){@autoreleasepool{
 dlopen("/System/Library/Frameworks/Photos.framework/Photos",RTLD_NOW);
 for(NSString*n in @[@"PHPerson",@"PHFace",@"PHAsset",@"PHFetchOptions"]){Class c=NSClassFromString(n);printf("== %s %p super %s\n",n.UTF8String,c,c?class_getName(class_getSuperclass(c)):"-");
  for(int k=0;k<2;k++){unsigned m=0;Method*l=class_copyMethodList(k?c:object_getClass(c),&m);
   for(unsigned i=0;i<m;i++){NSString*s=NSStringFromSelector(method_getName(l[i]));
    if([n isEqual:@"PHAsset"]&&[s rangeOfString:@"erson|ace|uration|esthetic" options:NSRegularExpressionSearch].location==NSNotFound)continue;
    if([n isEqual:@"PHFetchOptions"]&&[s rangeOfString:@"erson|etection|ibrary|erify" options:NSRegularExpressionSearch].location==NSNotFound)continue;
    printf("%s%s %s\n",k?"-":"+",s.UTF8String,method_getTypeEncoding(l[i]));}}}
}return 0;}
