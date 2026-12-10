// DKShareRuntimeMetadata.h — Foundation 运行时元数据读取，不访问业务对象字段值。
#ifndef DKShareRuntimeMetadata_h
#define DKShareRuntimeMetadata_h
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif
NSArray<NSDictionary *> *DKShareRuntimeClassMetadata(Class cls, NSUInteger superclassDepth);
NSDictionary *DKShareRuntimeObjectMetadata(id object);
NSDictionary *DKShareRuntimeObjectMetadataWithElementClasses(id object, NSArray<Class> *__autoreleasing *elementClasses);
NSDictionary *DKShareRuntimeBlockMetadata(id callback);
#ifdef __cplusplus
}
#endif
#endif
