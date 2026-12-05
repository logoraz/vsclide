(defpackage :clide/tests/base/language
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/base/language
                #:documentation-body)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:with-ide
                #:connect-ide
                #:eval-ide
                #:compile-ide)
  (:documentation "The language methods."))

(in-package :clide/tests/base/language)


;;; Code:

(in-suite base-suite)

;;; Language tests

(defun complete-ide (session prefix &optional package)
  "Send ide/complete for PREFIX and return the items."
  (let ((params (make-object "prefix" prefix)))
    (when package
      (setf (gethash "package" params) package))
    (gethash "items" (result (rpc session "ide/complete" params)))))

(defun item-labelled (items label)
  "Return the completion item in ITEMS with LABEL, or NIL."
  (find label items :test #'string=
                    :key (lambda (item) (gethash "label" item))))

(test complete-matches-flexibly
  "Letters spread over a name complete it, with the match chunks."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((items (complete-ide session "mvb" "COMMON-LISP-USER"))
           (item (item-labelled items "multiple-value-bind")))
      (is (not (null item)))
      (is (string= "macro" (gethash "kind" item)))
      (is (numberp (gethash "score" item)))
      (let ((chunk (aref (gethash "chunks" item) 0)))
        (is (= 0 (gethash "start" chunk)))
        (is (stringp (gethash "text" chunk)))))))

(test complete-follows-the-package
  "A symbol of another package completes when that package is current."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defpackage :locutus-package (:use :cl))")
    (eval-ide session "(defun locutus-package::locutus-thing () 1)"
              "LOCUTUS-PACKAGE")
    (is (item-labelled (complete-ide session "locutus-th" "LOCUTUS-PACKAGE")
                       "locutus-thing"))
    (is (null (item-labelled (complete-ide session "locutus-th"
                                           "COMMON-LISP-USER")
                             "locutus-thing")))))

(test complete-nothing-for-an-empty-prefix
  "No prefix, no items."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= 0 (length (complete-ide session ""))))))

(test arglist-of-a-function
  "A function has an arglist; an unknown name has none."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defun locutus-args (a &optional b) (list a b))")
    (let ((result (result (rpc session "ide/arglist"
                               (make-object "name" "locutus-args")))))
      (is (search "&OPTIONAL" (string-upcase (gethash "arglist" result)))))
    (is (eq 'null (gethash "arglist"
                           (result (rpc session "ide/arglist"
                                        (make-object "name"
                                                     "locutus-unknown"))))))))

(defun types-ide (session names &optional package)
  "Send ide/types for NAMES and return the booleans."
  (let ((params (make-object "names" (coerce names 'vector))))
    (when package
      (setf (gethash "package" params) package))
    (coerce (gethash "types" (result (rpc session "ide/types" params)))
            'list)))

(test types-of-names
  "A class, a structure and a deftype are types; other names are not."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defclass locutus-class () ())")
    (eval-ide session "(defstruct locutus-struct a)")
    (eval-ide session "(deftype locutus-type () 'integer)")
    (is (equal '(t t t nil nil t nil)
               (types-ide session
                          '("locutus-class" "locutus-struct"
                            "locutus-type" "locutus-unknown" "car"
                            "cl:hash-table" "")
                          "COMMON-LISP-USER")))
    (is (null (types-ide session '())))))

(test documentation-of-a-function
  "The docstring comes back without slynk's heading."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session
              "(defun locutus-docs (a) \"Locutus docstring.\" a)")
    (let ((text (gethash "text"
                         (result (rpc session "ide/documentation"
                                      (make-object "name" "locutus-docs"))))))
      (is (search "Locutus docstring." text))
      (is (null (search "Documentation for the symbol" text))))
    (is (eq 'null (gethash "text"
                           (result (rpc session "ide/documentation"
                                        (make-object "name"
                                                     "locutus-unknown"))))))))

(test documentation-body-cases
  "Headings are cut; missing documentation is NIL."
  (is (string= "Function:" (documentation-body
                            (format nil "Documentation for the symbol X:~2%~
                                         Function:"))))
  (is (null (documentation-body
             (format nil "Documentation for the symbol X:~2%Not documented."))))
  (is (null (documentation-body "No such symbol, X.")))
  (is (null (documentation-body nil))))

(test definitions-are-found
  "A name of a loaded system has a definition with a file."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((result (result (rpc session "ide/definitions"
                                (make-object "name" "slynk:create-server"))))
           (definitions (gethash "definitions" result)))
      (is (plusp (length definitions)))
      (let ((location (gethash "location" (aref definitions 0))))
        (is (stringp (gethash "file" location)))
        (is (integerp (gethash "position" location)))))))

(test definitions-of-an-unknown-name
  "A name that is nowhere has no definitions."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= 0 (length (gethash "definitions"
                              (result (rpc session "ide/definitions"
                                           (make-object
                                            "name" "locutus-nowhere")))))))))

(test xref-finds-callers
  "A loaded function has its callers, with a location."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (compile-ide session "(defun locutus-callee () 1)"
                 :file "/tmp/locutus-xref.lisp")
    (compile-ide session "(defun locutus-caller () (locutus-callee))"
                 :file "/tmp/locutus-xref.lisp")
    (let* ((result (result (rpc session "ide/xref"
                                (make-object
                                 "name" "locutus-callee"
                                 "package" "COMMON-LISP-USER"))))
           (references (gethash "references" result)))
      (is (plusp (length references)))
      (let ((reference (aref references 0)))
        (is (string= "calls" (gethash "kind" reference)))
        (is (search "LOCUTUS-CALLER" (string-upcase
                                      (gethash "name" reference))))))))

(test xref-in-a-compiled-file
  "Callers found after compiling and loading a file, in its own package."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((file (format nil "/tmp/locutus-xref-~d.lisp" (random 1000000))))
      (with-open-file (out file :direction :output :if-exists :supersede)
        (write-string "(defpackage :locutus-xf (:use :cl))
(in-package :locutus-xf)
(defun callee (x) (* 2 x))
(defun caller-one (x) (callee x))
" out))
      (unwind-protect
           (progn
             (result (rpc session "ide/compileFile"
                          (make-object "file" file "load" t)))
             (let ((references
                     (gethash "references"
                              (result (rpc session "ide/xref"
                                           (make-object
                                            "name" "callee"
                                            "package" "locutus-xf"))))))
               (is (plusp (length references)))))
        (ignore-errors (delete-file file))
        (ignore-errors (delete-file (compile-file-pathname file)))))))

(test xref-of-an-unknown-name
  "A name that is nowhere has no references."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= 0 (length (gethash "references"
                              (result (rpc session "ide/xref"
                                           (make-object
                                            "name" "locutus-nowhere")))))))))

(defun compile-variable-uses (session)
  "Compile a special variable with a binder, a setter and a reader."
  (dolist (code '("(defvar *locutus-xv* 1)"
                  "(defun locutus-binder () (let ((*locutus-xv* 2)) 0))"
                  "(defun locutus-setter () (setf *locutus-xv* 3))"
                  "(defun locutus-reader () *locutus-xv*)"))
    (compile-ide session code :file "/tmp/locutus-xref-kinds.lisp")))

(defun xref-kinds-found (session &rest params)
  "Return the sorted kinds ide/xref reports for *locutus-xv*, with
PARAMS, alternating names and values, added to the request."
  (let ((request (make-object "name" "*locutus-xv*"
                              "package" "COMMON-LISP-USER")))
    (loop :for (key value) :on params :by #'cddr
          :do (setf (gethash key request) value))
    (sort (remove-duplicates
           (map 'list (lambda (reference) (gethash "kind" reference))
                (gethash "references"
                         (result (rpc session "ide/xref" request))))
           :test #'string=)
          #'string<)))

(test xref-searches-every-kind-by-default
  "Without kinds, a variable's bindings, references and sets all show."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (compile-variable-uses session)
    (is (equal '("binds" "references" "sets")
               (xref-kinds-found session)))))

(test xref-kinds-narrow-the-search
  "Only the kinds asked for are reported."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (compile-variable-uses session)
    (is (equal '("sets")
               (xref-kinds-found session "kinds" (vector "sets"))))
    (is (equal '("binds" "sets")
               (xref-kinds-found session "kinds" (vector "sets" "binds"))))
    (is (equal '("binds" "references" "sets")
               (xref-kinds-found session "kinds" (vector))))))

(test xref-rejects-a-bad-kind
  "A kind that is not one, or kinds that is not an array, is invalid."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= -32602 (error-code
                   (rpc session "ide/xref"
                        (make-object "name" "car"
                                     "kinds" (vector "locutus"))))))
    (is (= -32602 (error-code
                   (rpc session "ide/xref"
                        (make-object "name" "car" "kinds" "calls")))))))

(test language-needs-a-connection
  "Language requests before connecting are not-connected errors."
  (with-ide (session slynk-port)
    (dolist (method '("ide/complete" "ide/arglist" "ide/documentation"
                      "ide/definitions" "ide/xref"))
      (is (= -32002 (error-code
                     (rpc session method
                          (make-object "prefix" "a" "name" "a"))))))))
