// SPDX-License-Identifier: MIT
// Godot 4.8 x64 C ABI. The extension has no C++ runtime dependencies.
#include "gdextension_interface.h"
#include "campaign.h"
#include "cinema.h"

namespace {
GDExtensionInterfaceGetProcAddress resolve;
GDExtensionClassLibraryPtr library;
GDExtensionInterfacePackedInt32ArrayOperatorIndex elements;
GDExtensionTypeFromVariantConstructorFunc unpack;
GDExtensionVariantFromTypeConstructorFunc pack;
GDExtensionPtrBuiltInMethod size_of;
GDExtensionPtrDestructor drop_array;
GDExtensionInterfaceVariantGetType type_of;
GDExtensionInterfaceVariantNewNil nil;

#define API(name, type) reinterpret_cast<GDExtensionInterface##type>(resolve(name))
constexpr auto ARRAY = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;

struct Name {
	void *value;
	explicit Name(const char *name) {
		API("string_name_new_with_latin1_chars", StringNameNewWithLatin1Chars)(&value, name, false);
	}
	~Name() {
		API("variant_get_ptr_destructor", VariantGetPtrDestructor)(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&value);
	}
};

// The native method takes a bounded PackedInt32Array. Modify a detached
// copy and return it, so two shots never share mutable simulation state.
struct Operation {
	const char *name;
	int count;
	void (*run)(lw::Word *);
};
Operation operations[] = {
	{"advance", lw::Shot::COUNT + 4, lw::Shot::run},
	{"damage", lw::Damage::COUNT, lw::Damage::run},
	{"shield_damage", lw::Damage::COUNT+1, lw::Damage::shielded},
	{"research", lw::Research::COUNT, lw::Research::run},
	{"quote", lw::Research::QUOTE, lw::Research::quote},
	{"improve", lw::Improvements::COUNT, lw::Improvements::run},
	{"recharge", 4, lw::Tactics::recharge},
	{"tactics", lw::Tactics::COUNT, lw::Tactics::run},
	{"transport", lw::Transport::COUNT, lw::Transport::run},
	{"splash", lw::Splash::COUNT, lw::Splash::run},
	{"opening", 0, nullptr},
	{"briefing", lw::Briefing::COUNT, lw::Briefing::run},
	{"campaign", -1, nullptr},
	{"portrait", -2, nullptr},
	{"cinema", -3, nullptr},
};

void call(void *data, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr out, GDExtensionCallError *error) {
	auto &op = *static_cast<Operation *>(data);
	error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
	error->argument = 0;
	error->expected = ARRAY;
	if (argc != 1 || type_of(args[0]) != ARRAY) {
		nil(out);
		return;
	}
	alignas(8) uint8_t array[16]; // PackedInt32Array, double and float x64 builds
	unpack(array, const_cast<void *>(args[0]));
	int64_t size = 0;
	size_of(array, nullptr, &size, 0);
	if (op.count == -3) {
		if (size>=lw::Cinema::INPUT && size<=lw::Cinema::INPUT+lw::Cinema::MAX_PACKET/4 &&
				lw::Cinema::decode(elements(array,0),size))
			pack(out,array);
		else
			nil(out);
		error->error = GDEXTENSION_CALL_OK;
	} else if (op.count == -2) {
		if (size>=lw::Portrait::HEADER && lw::Portrait::decode(elements(array,0),size))
			pack(out,array);
		else
			nil(out); // An unsupported optional clip falls back to the unit sprite.
		error->error = GDEXTENSION_CALL_OK;
	} else if (op.count == -1 && size >= lw::Campaign::FIXED && lw::Campaign::valid(elements(array, 0), size)) {
		lw::Campaign state(elements(array, 0));
		state.step();
		pack(out, array);
		error->error = GDEXTENSION_CALL_OK;
	} else if (op.run ? size == op.count : op.count == 0 && lw::Opening::valid(size)) {
		if (op.run) {
			op.run(elements(array, 0));
		} else {
			lw::Opening::run(elements(array, 0), size);
		}
		pack(out, array);
		error->error = GDEXTENSION_CALL_OK;
	} else {
		nil(out);
	}
	drop_array(array);
}

void initialize(void *, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	Name cls("LoreWarsCombat"), parent("Object"), empty(""), field("state"), size("size");
	elements = API("packed_int32_array_operator_index", PackedInt32ArrayOperatorIndex);
	type_of = API("variant_get_type", VariantGetType);
	nil = API("variant_new_nil", VariantNewNil);
	unpack = API("get_variant_to_type_constructor", GetVariantToTypeConstructor)(ARRAY);
	pack = API("get_variant_from_type_constructor", GetVariantFromTypeConstructor)(ARRAY);
	drop_array = API("variant_get_ptr_destructor", VariantGetPtrDestructor)(ARRAY);
	size_of = API("variant_get_ptr_builtin_method", VariantGetPtrBuiltinMethod)(ARRAY, &size, 3173160232);
	if (!size_of) {
		return;
	}
	GDExtensionClassCreationInfo6 info{};
	info.is_abstract = info.is_exposed = true;
	API("classdb_register_extension_class6", ClassdbRegisterExtensionClass6)(library, &cls, &parent, &info);

	void *blank = nullptr; // Empty Godot String
	GDExtensionPropertyInfo argument{ARRAY, &field, &empty, 0, &blank, 6};
	GDExtensionClassMethodArgumentMetadata meta{};
	for (auto &op : operations) {
		Name name(op.name);
		GDExtensionClassMethodInfo method{};
		method.name = &name;
		method.method_userdata = &op;
		method.call_func = call;
		method.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_STATIC | GDEXTENSION_METHOD_FLAG_VARARG;
		method.has_return_value = true;
		method.return_value_info = &argument;
		method.argument_count = 1;
		method.arguments_info = &argument;
		method.arguments_metadata = &meta;
		API("classdb_register_extension_class_method", ClassdbRegisterExtensionClassMethod)(library, &cls, &method);
	}
}

void terminate(void *, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE && size_of) {
		Name cls("LoreWarsCombat");
		API("classdb_unregister_extension_class", ClassdbUnregisterExtensionClass)(library, &cls);
	}
}
} // namespace

#ifdef _WIN32
#define LW_EXPORT __declspec(dllexport)
#else
#define LW_EXPORT __attribute__((visibility("default")))
#endif
extern "C" LW_EXPORT GDExtensionBool lw_combat_init(GDExtensionInterfaceGetProcAddress get,
		GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
	resolve = get;
	library = lib;
	if (!resolve("classdb_register_extension_class6")) {
		return false;
	}
	init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	init->initialize = initialize;
	init->deinitialize = terminate;
	init->userdata = nullptr;
	return true;
}
