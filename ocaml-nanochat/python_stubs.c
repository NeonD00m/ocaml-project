#define PY_SSIZE_T_CLEAN
#include <Python.h>
#include <stdint.h>
#include <string.h>
#include <caml/alloc.h>
#include <caml/custom.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

/* The bridge runs on the initializing OCaml domain and holds the GIL. */
#define PY(v) (*(PyObject **)Data_custom_val(v))

static void release(value v) { Py_DECREF(PY(v)); }

static struct custom_operations py_operations = {
    "csen171.nanochat.python", release,
    custom_compare_default, custom_hash_default,
    custom_serialize_default, custom_deserialize_default,
    custom_compare_ext_default, custom_fixed_length_default
};

static void fail(const char *operation) {
    if (PyErr_Occurred()) PyErr_Print();
    caml_failwith(operation);
}

static value own(PyObject *object) {
    if (!object) fail("Python operation failed");
    value handle = caml_alloc_custom_mem(&py_operations, sizeof object, 4096);
    PY(handle) = object;
    return handle;
}

CAMLprim value bridge_init(value unit) {
    Py_Initialize();
    return Val_unit;
}

CAMLprim value bridge_import(value name) {
    CAMLparam1(name);
    CAMLreturn(own(PyImport_ImportModule(String_val(name))));
}

CAMLprim value bridge_attr(value object, value name) {
    CAMLparam2(object, name);
    CAMLreturn(own(PyObject_GetAttrString(PY(object), String_val(name))));
}

CAMLprim value bridge_set_attr(value object, value name, value v) {
    if (PyObject_SetAttrString(PY(object), String_val(name), PY(v)) < 0)
        fail("Could not set Python attribute");
    return Val_unit;
}

CAMLprim value bridge_get(value object, value key) {
    CAMLparam2(object, key);
    CAMLreturn(own(PyObject_GetItem(PY(object), PY(key))));
}

CAMLprim value bridge_slice(value object, value start, value stop) {
    CAMLparam3(object, start, stop);
    CAMLreturn(own(PySequence_GetSlice(PY(object), Long_val(start), Long_val(stop))));
}

CAMLprim value bridge_set(value object, value key, value v) {
    if (PyObject_SetItem(PY(object), PY(key), PY(v)) < 0)
        fail("Could not set Python item");
    return Val_unit;
}

static PyObject *tuple(value items) {
    mlsize_t size = Wosize_val(items);
    PyObject *result = PyTuple_New(size);
    if (!result) fail("Could not allocate a Python tuple");
    for (mlsize_t i = 0; i < size; ++i)
        PyTuple_SET_ITEM(result, i, Py_NewRef(PY(Field(items, i))));
    return result;
}

CAMLprim value bridge_call(value fn, value args, value keywords) {
    CAMLparam3(fn, args, keywords);
    PyObject *positional = tuple(args);
    PyObject *kw = PyDict_New();
    if (!kw) {
        Py_DECREF(positional);
        fail("Could not allocate Python keyword arguments");
    }
    for (mlsize_t i = 0; i < Wosize_val(keywords); ++i) {
        value pair = Field(keywords, i);
        if (PyDict_SetItemString(kw, String_val(Field(pair, 0)), PY(Field(pair, 1))) < 0) {
            Py_DECREF(positional);
            Py_DECREF(kw);
            fail("Could not set a Python keyword argument");
        }
    }
    PyObject *result = PyObject_Call(PY(fn), positional, kw);
    Py_DECREF(positional);
    Py_DECREF(kw);
    CAMLreturn(own(result));
}

CAMLprim value bridge_none(value unit) { return own(Py_NewRef(Py_None)); }
CAMLprim value bridge_dict(value unit) { return own(PyDict_New()); }
CAMLprim value bridge_int(value n) { return own(PyLong_FromLongLong(Long_val(n))); }
CAMLprim value bridge_bool(value v) { return own(PyBool_FromLong(Bool_val(v))); }
CAMLprim value bridge_float(value x) { return own(PyFloat_FromDouble(Double_val(x))); }

CAMLprim value bridge_string(value s) {
    CAMLparam1(s);
    CAMLreturn(own(PyUnicode_DecodeUTF8(String_val(s), caml_string_length(s), "strict")));
}

CAMLprim value bridge_tuple(value items) {
    CAMLparam1(items);
    CAMLreturn(own(tuple(items)));
}

CAMLprim value bridge_int64_buffer(value values) {
    CAMLparam1(values);
    mlsize_t count = Wosize_val(values);
    PyObject *buffer = PyByteArray_FromStringAndSize(NULL, count * sizeof(int64_t));
    if (!buffer) fail("Could not allocate token buffer");
    char *bytes = PyByteArray_AS_STRING(buffer);
    for (mlsize_t i = 0; i < count; ++i) {
        int64_t n = Long_val(Field(values, i));
        memcpy(bytes + i * sizeof n, &n, sizeof n);
    }
    CAMLreturn(own(buffer));
}

CAMLprim value bridge_as_int(value object) {
    long long n = PyLong_AsLongLong(PY(object));
    if (PyErr_Occurred()) fail("Expected a Python integer");
    if (n < Min_long || n > Max_long) caml_failwith("Python integer is outside OCaml int range");
    return Val_long(n);
}

CAMLprim value bridge_as_bool(value object) {
    int result = PyObject_IsTrue(PY(object));
    if (result < 0) fail("Expected a Python truth value");
    return Val_bool(result);
}

CAMLprim value bridge_as_float(value object) {
    double x = PyFloat_AsDouble(PY(object));
    if (PyErr_Occurred()) fail("Expected a Python float");
    return caml_copy_double(x);
}

CAMLprim value bridge_as_string(value object) {
    CAMLparam1(object);
    Py_ssize_t len;
    const char *text = PyUnicode_AsUTF8AndSize(PY(object), &len);
    if (!text) fail("Expected a Python string");
    CAMLreturn(caml_alloc_initialized_string(len, text));
}

CAMLprim value bridge_length(value object) {
    Py_ssize_t result = PyObject_Length(PY(object));
    if (result < 0) fail("Expected a Python sequence");
    return Val_long(result);
}

CAMLprim value bridge_as_ints(value object) {
    CAMLparam1(object);
    CAMLlocal1(result);
    PyObject *sequence = PySequence_Fast(PY(object), "Expected token sequence");
    if (!sequence) fail("Expected token sequence");
    Py_ssize_t len = PySequence_Fast_GET_SIZE(sequence);
    result = caml_alloc(len, 0);
    for (Py_ssize_t i = 0; i < len; ++i) {
        long n = PyLong_AsLong(PySequence_Fast_GET_ITEM(sequence, i));
        if (PyErr_Occurred()) {
            Py_DECREF(sequence);
            fail("Expected an integer token");
        }
        Field(result, i) = Val_long(n);
    }
    Py_DECREF(sequence);
    CAMLreturn(result);
}
