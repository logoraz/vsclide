(defpackage :clide/tests/reader/reader
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:reader-suite)
  (:import-from :clide/reader/reader
                #:scan)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children
                #:node-detail
                #:problem-kind)
  (:import-from :clide/base/slynk-wire
                #:sym)
  (:documentation "The Eclector reader arm."))

(in-package :clide/tests/reader/reader)


;;; Code:

(in-suite reader-suite)

;;; Reader

(defun kinds (nodes)
  "Return the kinds of NODES, in order."
  (mapcar #'node-kind nodes))

(defun spans (text nodes)
  "Return the source substring of each of NODES, in order."
  (mapcar (lambda (node)
            (subseq text (node-start node) (node-end node)))
          nodes))

(test reader-atoms
  "Each kind of atom is told apart and covers exactly its own text."
  (let* ((text "foo :kw \"s\" #\\a 12 'x #'f #(1 2) pkg:sym #:g")
         (nodes (scan text)))
    (is (equal '(:symbol :keyword :string :character :number
                 :quote :quote :vector :symbol :symbol)
               (kinds nodes)))
    (is (equal '("foo" ":kw" "\"s\"" "#\\a" "12" "'x" "#'f" "#(1 2)"
                 "pkg:sym" "#:g")
               (spans text nodes)))))

(test reader-nested-lists
  "A list carries its elements as children, nested lists included."
  (let* ((text "(defun foo (x) x)")
         (list (first (scan text))))
    (is (eq :list (node-kind list)))
    (is (= 0 (node-start list)))
    (is (= (length text) (node-end list)))
    (is (equal '(:symbol :symbol :list :symbol)
               (kinds (node-children list))))
    (is (equal '("(x)")
               (spans text (list (third (node-children list))))))))

(test reader-interns-nothing
  "Scanning a symbol of an unknown package neither fails nor interns."
  (let ((name "LOCUTUS-NO-SUCH-SYMBOL"))
    (multiple-value-bind (nodes problems)
        (scan (format nil "no-such-package:~a" name))
      (is (equal '(:symbol) (kinds nodes)))
      (is (null problems))
      (is (null (find-package "NO-SUCH-PACKAGE")))
      (is (null (find-symbol name :cl-user))))))

(test reader-comments
  "Line and block comments come back as skipped nodes."
  (let* ((text (format nil "; one~%#| two |# (x)"))
         (nodes (scan text)))
    (is (equal '(:skipped :skipped :list) (kinds nodes)))
    (is (equal (list (format nil "; one~%") "#| two |#" "(x)")
               (spans text nodes)))))

(test reader-features
  "The branch a feature expression rejects is a skipped node."
  (let* ((text "#+sbcl (yes) #-sbcl (no)")
         (nodes (scan text :features '(:sbcl))))
    (is (equal '(:dispatch :skipped) (kinds nodes)))
    (is (equal '("#+sbcl (yes)" "#-sbcl (no)") (spans text nodes))))
  (let ((nodes (scan "#+sbcl (yes) #-sbcl (no)" :features '(:ccl))))
    (is (equal '(:skipped :dispatch) (kinds nodes)))))

(test reader-feature-operators
  "AND, OR and NOT are evaluated against the given features."
  (let ((nodes (scan "#+(and sbcl (not win)) (a) #+(or ccl ecl) (b)"
                     :features '(:sbcl))))
    (is (equal '(:dispatch :skipped) (kinds nodes)))))

(test reader-skipped-detail
  "A skipped feature branch records why it was skipped."
  (let ((node (first (scan "#+nope (x)" :features '()))))
    (is (eq :skipped (node-kind node)))
    (is (equal '(:sharpsign-plus :nope)
               (let ((detail (node-detail node)))
                 (list (car detail)
                       (intern (string (cdr detail)) :keyword)))))))

(test reader-unterminated
  "An unterminated list ends at the end of the text and is reported."
  (let ((text "(defun foo (x) (+ x"))
    (multiple-value-bind (nodes problems) (scan text)
      (is (equal '(:list) (kinds nodes)))
      (is (= (length text) (node-end (first nodes))))
      (is (member :unterminated-list (mapcar #'problem-kind problems))))))

(test reader-unterminated-string
  "An unterminated string runs to the end of the text."
  (let ((text "(a \"open"))
    (multiple-value-bind (nodes problems) (scan text)
      (is (equal '(:list) (kinds nodes)))
      (is (= (length text) (node-end (first nodes))))
      (is (member :unterminated-string (mapcar #'problem-kind problems))))))

(test reader-stray-close
  "A stray close parenthesis is skipped and the next form still reads."
  (multiple-value-bind (nodes problems) (scan "(a) ) (b)")
    (is (equal '(:list :skipped :list) (kinds nodes)))
    (is (= 1 (length problems)))))

(test reader-no-read-eval
  "#. is a problem, never an evaluation."
  (multiple-value-bind (nodes problems) (scan "#.(error \"boom\") (ok)")
    (is (= 2 (length nodes)))
    (is (member :read-time-evaluation-inhibited
                (mapcar #'problem-kind problems)))))

(test reader-bad-dispatch
  "An unreadable dispatch does not stop the scan."
  (let ((nodes (scan "#<bad> (ok)")))
    (is (eq :list (node-kind (car (last nodes)))))))

(test reader-always-ends
  "Hostile fragments terminate and every range stays inside the text."
  (dolist (text '("" "(" ")" "\"" "#" "#\\" "|" "'" "`(a ,@" "#|" "(a . )"
                  "#+" "#+sbcl" "((((" "a:b:c" ":" "\\"))
    (let ((nodes (scan text)))
      (dolist (node nodes)
        (is (<= 0 (node-start node) (node-end node) (length text)))))))
