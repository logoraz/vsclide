(defpackage :clide/reader/forms
  (:use :cl)
  (:import-from :clide/reader/lexicon
                #:strip-package)
  (:export #:find-form
           #:define-forms
           #:form-role
           #:form-kind
           #:form-shape
           #:form-code-keys
           #:form-lambda-keys
           #:form-slot-keys)
  (:documentation "What each Lisp form does, for the highlighting.

This is the static arm: a table of names, with no reader and no image,
and the one place to say that a macro defines, binds or controls.  The
reader (tokens.lisp) walks the text and asks this table what a head
means; it knows nothing of particular names.  What the standard names
is first, then what common libraries add, so that their forms color
without an image.  DEFINE-FORMS adds more."))

(in-package :clide/reader/forms)


;;; Code:
;;;
;;; A form has a ROLE:
;;;
;;;   :special    colors its head, and its body is code
;;;   :data       colors its head, and its body is data (quote, declare)
;;;   :definer    defines something of KIND, :function, :variable, :type
;;;               or :package, and SHAPE says what follows the name:
;;;                 :lambda-list  a lambda list, then code
;;;                 :method       as :lambda-list after any qualifiers,
;;;                               but a required parameter may be a list
;;;                               of the name and its specializer, as
;;;                               defmethod
;;;                 :code         code
;;;                 :data         data, as in defpackage
;;;                 :struct       slot...; each (name default option...),
;;;                               the default code, as defstruct; an
;;;                               option of the name that begins with one
;;;                               of the LAMBDA-KEYS of the form has a
;;;                               lambda list as its third element, as
;;;                               :constructor; one that begins with
;;;                               one of the SLOT-KEYS has slots after
;;;                               the name, as :include
;;;                 :class        (supers) (slot...) option..., as defclass;
;;;                               data, but for the form after a keyword
;;;                               in the CODE-KEYS of the form, in a slot,
;;;                               and the arguments of an option that
;;;                               begins with one, as :initform, :report
;;;   :binder    binds names for its body, and SHAPE says how:
;;;                 :let          ((var init)...) body
;;;                 :simple       (var form...) body, as dolist
;;;                 :values       (var...) form body, as multiple-value-bind
;;;                 :destructure  lambda-list form body
;;;                 :lambda       lambda-list body
;;;                 :functions    ((name lambda-list body...)...) body
;;;                 :recursive    as :functions, the names in scope inside
;;;                 :do           ((var init step)...) (test result...) body
;;;                 :clauses      form (name (var...) body...)..., as
;;;                               handler-case
;;;                 :handlers     ((type form)...) body, as handler-bind
;;;                 :names        (name...) body, as with-gensyms
;;;                 :loop         the clauses of loop

(defclass form ()
  ((role :initarg :role :initform nil :reader form-role)
   (kind :initarg :kind :initform nil :reader form-kind)
   (shape :initarg :shape :initform nil :reader form-shape)
   (code-keys :initarg :code-keys :initform '() :reader form-code-keys)
   (lambda-keys :initarg :lambda-keys :initform '()
                :reader form-lambda-keys)
   (slot-keys :initarg :slot-keys :initform '() :reader form-slot-keys))
  (:documentation "What a form does: its ROLE, the KIND of a definer,
its SHAPE, the CODE-KEYS of a :class and the LAMBDA-KEYS and SLOT-KEYS of
a :struct, keywords written in lower case."))

(defmethod print-object ((form form) stream)
  (print-unreadable-object (form stream :type t)
    (format stream "~s ~s ~s" (form-role form) (form-kind form)
            (form-shape form))))

(defun make-form (role kind shape &optional code-keys lambda-keys
                                    slot-keys)
  "Return a form of ROLE, KIND and SHAPE, with the keys given."
  (make-instance 'form :role role :kind kind :shape shape
                       :code-keys code-keys :lambda-keys lambda-keys
                       :slot-keys slot-keys))

(defvar *forms* (make-hash-table :test 'equal)
  "The forms known, by lower case name without a package.")

(defun define-forms (role names &key kind shape code-keys lambda-keys
                                   slot-keys)
  "Say that each of NAMES, strings, is a form of ROLE.  A later
definition of a name replaces an earlier one."
  (dolist (name names)
    (setf (gethash (string-downcase name) *forms*)
          (make-form role kind shape
                     (mapcar #'string-downcase code-keys)
                     (mapcar #'string-downcase lambda-keys)
                     (mapcar #'string-downcase slot-keys)))))

(defun find-form (name)
  "Return what is known of the form NAME, written with any case and with
any package prefix, or NIL.  Any name beginning with define- defines a
:type whose body is data, as the grammar has it."
  (let ((lower (string-downcase (strip-package name))))
    (or (values (gethash lower *forms*))
        (and (> (length lower) 7)
             (string= "define-" lower :end2 7)
             (every (lambda (char)
                      (or (alphanumericp char) (char= char #\-)))
                    lower)
             (make-form :definer :type :data)))))


;;; The standard

(define-forms :special
  '("block" "catch" "eval-when" "flet" "function" "go" "if"
    "labels" "lambda" "let" "let*" "load-time-value" "locally"
    "macrolet" "multiple-value-call" "multiple-value-prog1"
    "progn" "progv" "quote" "return-from" "setq"
    "symbol-macrolet" "tagbody" "the" "throw" "unwind-protect"))

(define-forms :special
  '("and" "assert" "case" "ccase" "check-type" "cond"
    "ctypecase" "declaim" "in-package" "declare"
    "destructuring-bind" "do" "do*" "do-all-symbols"
    "do-external-symbols" "do-symbols" "dolist" "dotimes"
    "ecase" "error" "etypecase" "handler-bind" "handler-case"
    "ignore-errors" "loop" "or" "multiple-value-bind"
    "multiple-value-list" "multiple-value-setq" "nth-value"
    "otherwise" "pop" "prog" "prog1" "prog2" "prog*" "push"
    "pushnew" "restart-bind" "restart-case" "return" "setf"
    "signal" "typecase" "unless" "warn" "when" "while"
    "with-accessors" "with-condition-restarts" "with-open-file"
    "with-open-stream" "with-output-to-string"
    "with-input-from-string" "with-slots"
    "with-standard-io-syntax" "with-simple-restart"
    "with-compilation-unit" "with-package-iterator"
    "with-hash-table-iterator" "incf" "decf"
    "define-symbol-macro" "ignore" "ignorable" "dynamic-extent"
    "inline" "notinline" "optimize" "special" "type" "ftype"))

(define-forms :data '("quote" "declare"))

(define-forms :binder '("let" "let*" "symbol-macrolet" "prog" "prog*")
  :shape :let)
(define-forms :binder '("dolist" "dotimes" "do-symbols" "do-external-symbols"
                        "do-all-symbols" "with-open-file" "with-open-stream"
                        "with-output-to-string" "with-input-from-string"
                        "with-hash-table-iterator" "with-package-iterator")
  :shape :simple)
(define-forms :binder '("multiple-value-bind" "with-slots" "with-accessors")
  :shape :values)
(define-forms :binder '("destructuring-bind") :shape :destructure)
(define-forms :binder '("lambda") :shape :lambda)
(define-forms :binder '("flet" "macrolet") :shape :functions)
(define-forms :binder '("labels") :shape :recursive)
(define-forms :binder '("do" "do*") :shape :do)
(define-forms :binder '("handler-case" "restart-case") :shape :clauses)
(define-forms :binder '("handler-bind" "restart-bind") :shape :handlers)
(define-forms :binder '("loop") :shape :loop)

(define-forms :definer '("defun" "defmacro" "defgeneric"
                         "define-compiler-macro" "define-modify-macro"
                         "defsetf" "define-setf-expander"
                         "define-method-combination")
  :kind :function :shape :lambda-list)
(define-forms :definer '("defmethod") :kind :function :shape :method)
(define-forms :definer '("defvar" "defparameter" "defconstant"
                         "define-symbol-macro")
  :kind :variable :shape :code)
(define-forms :definer '("defclass" "define-condition")
  :kind :type :shape :class
  :code-keys '(":initform" ":report" ":default-initargs"))
(define-forms :definer '("defstruct") :kind :type :shape :struct
  :lambda-keys '(":constructor") :slot-keys '(":include"))
(define-forms :definer '("deftype") :kind :type :shape :lambda-list)
(define-forms :definer '("defpackage") :kind :package :shape :data)


;;; ASDF and UIOP

(define-forms :definer '("defsystem") :kind :type :shape :data)
(define-forms :definer '("define-package") :kind :package :shape :data)


;;; Alexandria

(define-forms :definer '("define-constant") :kind :variable :shape :code)
(define-forms :binder '("when-let" "if-let" "when-let*" "if-let*")
  :shape :let)
(define-forms :binder '("with-gensyms" "with-unique-names" "once-only")
  :shape :names)


;;; Bordeaux-threads

(define-forms :special '("with-lock-held" "with-recursive-lock-held"))


;;; FiveAM

(define-forms :definer '("def-suite" "def-suite*") :kind :type :shape :data)
(define-forms :definer '("test" "def-test") :kind :function :shape :code)
(define-forms :special '("in-suite" "in-suite*" "is" "is-true" "is-false"
                         "signals" "finishes" "fail" "pass" "skip"))


;;; cl-ppcre

(define-forms :binder '("register-groups-bind") :shape :values)
