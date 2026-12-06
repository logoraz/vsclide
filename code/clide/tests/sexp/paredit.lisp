(defpackage :clide/tests/sexp/paredit
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:sexp-suite)
  (:import-from :clide/sexp/node
                #:make-node)
  (:import-from :clide/sexp/dialect
                #:dialect
                #:scan-text)
  (:import-from :clide/sexp/paredit
                #:paredit-edit
                #:paredit-operations
                #:apply-edits
                #:delimiters)
  (:documentation "Structural editing."))

(in-package :clide/tests/sexp/paredit)


;;; Code:

(in-suite sexp-suite)

;;; Helpers

(defun units (text index)
  "Return the UTF-16 offset of the character INDEX of TEXT."
  (+ index (count-if (lambda (char) (> (char-code char) #xFFFF)) text
                     :end index)))

(defun chars (text offset)
  "Return the index of the character of TEXT at the UTF-16 OFFSET."
  (let ((seen 0))
    (dotimes (index (length text) index)
      (when (>= seen offset)
        (return index))
      (incf seen (if (> (char-code (char text index)) #xFFFF) 2 1)))))

(defun marked (text selection)
  "Return TEXT with the SELECTION, a list of a start and an end in UTF-16
code units, shown as ^ for a cursor, or as { and } around a range."
  (destructuring-bind (start end) (mapcar (lambda (offset)
                                            (chars text offset))
                                          selection)
    (if (= start end)
        (concatenate 'string (subseq text 0 start) "^" (subseq text start))
        (concatenate 'string (subseq text 0 start) "{"
                     (subseq text start end) "}" (subseq text end)))))

(defun edit (operation marked-text &optional dialect)
  "Do OPERATION on MARKED-TEXT, whose cursor is ^ or whose selection is
inside { and }, written in DIALECT if one is given.  Return the text
after it, marked in the same way, or the keyword :REFUSED."
  (let* ((cursor (position #\^ marked-text))
         (open (position #\{ marked-text))
         (close (position #\} marked-text))
         (text (remove-if (lambda (char) (find char "^{}")) marked-text))
         (start (units text (or cursor open)))
         (end (units text (or cursor (and close (1- close))))))
    (multiple-value-bind (edits selection reason)
        (apply #'paredit-edit text operation start end
               (and dialect (list :dialect dialect)))
      (if reason
          :refused
          (marked (apply-edits text edits) selection)))))

(defmacro is-edit (operation from to)
  "Check that OPERATION turns the marked text FROM into TO."
  `(is (equal ,to (edit ,operation ,from))))

(defclass bracket-dialect (dialect) ()
  (:documentation "A dialect of words and lists written ( ) or [ ]."))

(defmethod delimiters ((dialect bracket-dialect))
  "Brackets end a token."
  "()[]")

(defmethod scan-text ((dialect bracket-dialect) text &key features)
  "Scan the words and the lists of TEXT, written with ( ) or [ ]."
  (declare (ignore features))
  (let ((i 0)
        (n (length text)))
    (labels ((skip-space ()
               (loop :while (and (< i n)
                                 (find (char text i) '(#\Space #\Newline)))
                     :do (incf i)))
             (read-form ()
               (let ((start i)
                     (char (char text i)))
                 (cond ((find char "([")
                        (incf i)
                        (let ((children (read-forms (if (char= char #\()
                                                        #\)
                                                        #\]))))
                          (make-node :list start i children nil)))
                       (t
                        (loop :while (and (< i n)
                                          (not (find (char text i)
                                                     " ()[]")))
                              :do (incf i))
                        (make-node :symbol start i '() nil)))))
             (read-forms (closer)
               (let ((forms '()))
                 (loop (skip-space)
                       (cond ((>= i n) (return))
                             ((char= (char text i) closer)
                              (incf i)
                              (return))
                             (t (push (read-form) forms))))
                 (nreverse forms))))
      (values (read-forms #\Nul) '()))))

(defmacro is-bracket-edit (operation from to)
  "Check that OPERATION turns the marked text FROM into TO, in a dialect
with [ ] lists."
  `(is (equal ,to (edit ,operation ,from
                        (make-instance 'bracket-dialect
                                       :name "Brackets")))))

;;; Moving

(test paredit-forward-and-backward-sexp
  "The cursor steps over one form, or out of the list at its end."
  (is-edit "forward-sexp" "(a ^b c)" "(a b^ c)")
  (is-edit "forward-sexp" "(a ^(b c) d)" "(a (b c)^ d)")
  (is-edit "forward-sexp" "(a ^\"b ) c\" d)" "(a \"b ) c\"^ d)")
  (is-edit "forward-sexp" "(a ^#\\) b)" "(a #\\)^ b)")
  (is-edit "forward-sexp" "(a ^#| note |# b)" "(a #| note |# b^)")
  (is-edit "forward-sexp" "(a ^#(1 2) b)" "(a #(1 2)^ b)")
  (is-edit "forward-sexp" "^" :refused)
  (is-edit "backward-sexp" "(a b^ c)" "(a ^b c)")
  (is-edit "backward-sexp" "(a #+sbcl b^ c)" "(a ^#+sbcl b c)")
  (is-edit "backward-sexp" "'(a b)^" "^'(a b)"))

(test paredit-moving-out-of-and-into-lists
  "Up and down move across a bracket."
  (is-edit "forward-up" "(a (b ^c) d)" "(a (b c)^ d)")
  (is-edit "backward-up" "(a (b ^c) d)" "(a ^(b c) d)")
  (is-edit "forward-up" "^x" :refused)
  (is-edit "forward-down" "(a ^(b c) d)" "(a (^b c) d)")
  (is-edit "forward-down" "(a ^#(1 2) b)" "(a #(^1 2) b)")
  (is-edit "forward-down" "(a ^#-sbcl (b c) d)" "(a #-sbcl (^b c) d)")
  (is-edit "backward-down" "(a (b c)^ d)" "(a (b c^) d)"))

(test paredit-expand-selection
  "A selection grows to the form around it, then to the list."
  (is-edit "expand-selection" "(a ^b c)" "(a {b} c)")
  (is-edit "expand-selection" "(a {b} c)" "({a b c})")
  (is-edit "expand-selection" "(a {(b cd)} e)" "({a (b cd) e})")
  (is-edit "expand-selection" "(defun f ()
  ^(g))" "(defun f ()
  {(g)})")
  (is-edit "expand-selection" "x^" "{x}"))

;;; Slurping and barfing

(test paredit-slurp
  "The bracket takes in the form beside it, with its quote."
  (is-edit "slurp-forward" "(a ^b) c d" "(a ^b c) d")
  (is-edit "slurp-forward" "(^) foo" "(^foo)")
  (is-edit "slurp-forward" "'(a ^b) c" "'(a ^b c)")
  (is-edit "slurp-forward" "(a ^b" :refused)
  (is-edit "slurp-forward" "(a ^b) ; (x" :refused)
  (is-edit "slurp-forward" "(a ^b)
 ; c
 d" "(a ^b
 ; c
 d)")
  (is-edit "slurp-backward" "x'(a ^b)" "'(x a ^b)")
  (is-edit "slurp-backward" "x #+sbcl (a ^b)" "#+sbcl (x a ^b)"))

(test paredit-barf
  "The bracket gives out the last or the first form."
  (is-edit "barf-forward" "(a b ^c)" "(a b) ^c")
  (is-edit "barf-forward" "(a ^b)" "(a) ^b")
  (is-edit "barf-forward" "(a ^b c" :refused)
  (is-edit "barf-backward" "(^a)" "^a ()")
  (is-edit "barf-backward" "(a ^b)" "a (^b)"))

;;; Restructuring

(test paredit-splice
  "Splicing drops the brackets, and may drop what lies on one side."
  (is-edit "splice" "(a (b ^c d) e)" "(a b ^c d e)")
  (is-edit "splice" "(^a b)" "^a b")
  (is-edit "splice" "(a #(1 ^2) b)" "(a 1 ^2 b)")
  (is-edit "splice" "^(a b)" :refused)
  (is-edit "splice-killing-backward" "(a (b ^c d) e)" "(a ^c d e)")
  (is-edit "splice-killing-forward" "(a (b ^c d) e)" "(a b^ e)"))

(test paredit-raise
  "The form at the cursor replaces the list around it."
  (is-edit "raise" "(a (b ^c d) e)" "(a ^c e)")
  (is-edit "raise" "'(a ^b)" "'^b")
  (is-edit "raise" "(a (b ^c) d" "(a ^c d")
  (is-edit "raise" "^" :refused))

(test paredit-wrap
  "A form or a selection goes inside new brackets."
  (is-edit "wrap-round" "(a ^b c)" "(a (^b) c)")
  (is-edit "wrap-round" "(a {b c} d)" "(a (^b c) d)")
  (is-edit "wrap-round" "(a '^b c)" "(a (^'b) c)")
  (is-edit "wrap-square" "(a ^b c)" "(a [^b] c)")
  (is-edit "wrap-round" "(a \"x^y\")" :refused)
  (is-edit "wrap-round" "(a ; c^d
 b)" :refused))

(test paredit-join-and-split
  "Join makes one of two neighbours; split makes two of one."
  (is-edit "join" "(a) ^(b)" "(a ^b)")
  (is-edit "join" "\"ab\" ^\"cd\"" "\"ab ^cd\"")
  (is-edit "join" "(a) ^b" :refused)
  (is-edit "split" "(a b ^c d)" "(a b)^ (c d)")
  (is-edit "split" "\"ab^cd\"" "\"ab\"^ \"cd\"")
  (is-edit "split" "(a b^c d)" :refused))

(test paredit-transpose
  "The forms on both sides of the cursor change places."
  (is-edit "transpose" "(a b^ c)" "(a c b^)")
  (is-edit "transpose" "(a ^b c)" "(b a^ c)")
  (is-edit "transpose" "a ^b" "b a^"))

;;; Killing

(test paredit-kill-sexp
  "A form goes, brackets and all, but a feature test goes with its form."
  (is-edit "kill-sexp" "(a ^b c)" "(a ^ c)")
  (is-edit "kill-sexp" "(a ^#+sbcl (b) c)" "(a ^ c)")
  (is-edit "kill-sexp" "(a ^#-sbcl (b c) d)" "(a ^ d)")
  (is-edit "kill-sexp" "(a ^b c" "(a ^ c"))

(test paredit-kill-line
  "Killing a line keeps the brackets balanced."
  (is-edit "kill-line" "(a ^b c) d" "(a ^) d")
  (is-edit "kill-line" "(foo ^(bar
 baz) qux) tail" "(foo ^ qux) tail")
  (is-edit "kill-line" "(a b ^ ; c
 d)" "(a b ^
 d)")
  (is-edit "kill-line" "(a \"hel^lo
world\" b)" "(a \"hel^
world\" b)")
  (is-edit "kill-line" "(a ^)" :refused)
  (is-edit "kill-line" "(a b ^   )" "(a b ^)"))

;;; Deleting

(test paredit-backward-delete
  "Delete steps over a bracket, and only removes an empty pair."
  (is-edit "backward-delete" "(a bc^ d)" "(a b^ d)")
  (is-edit "backward-delete" "(a (b)^ c)" "(a (b^) c)")
  (is-edit "backward-delete" "(a (^) b)" "(a ^ b)")
  (is-edit "backward-delete" "(a (^b) c)" "(a ^(b) c)")
  (is-edit "backward-delete" "(a \"\"^ b)" "(a \"^\" b)")
  (is-edit "backward-delete" "(a \"b\\\"^\" c)" "(a \"b^\" c)")
  (is-edit "backward-delete" "(a #\\(^ b)" "(a ^ b)"))

(test paredit-forward-delete
  "Delete steps over a bracket, and only removes an empty pair."
  (is-edit "forward-delete" "(a ^bc d)" "(a ^c d)")
  (is-edit "forward-delete" "(a ^(b) c)" "(a (^b) c)")
  (is-edit "forward-delete" "(a (^) c)" "(a ^ c)")
  (is-edit "forward-delete" "(a (b^) c)" "(a (b)^ c)")
  (is-edit "forward-delete" "(a ^\"\" c)" "(a ^ c)"))

;;; Text the reader cannot read

(test paredit-refuses-what-it-cannot-read
  "Forms the reader loses are no ground for an edit."
  (is-edit "forward-sexp" "^#.(+ 1 2) x" :refused)
  (is-edit "forward-sexp" "(a ^#S(point x 1) b)" :refused))

(test paredit-offsets-in-utf-16
  "The edits count UTF-16 code units, as the editor does, though an
astral character is one character of Lisp."
  (multiple-value-bind (edits selection)
      (paredit-edit "(😀 b) c" "slurp-forward" 4 4)
    (is (equal '((5 6 "") (8 8 ")")) edits))
    (is (equal '(4 4) selection)))
  (is-edit "forward-sexp" "(a ^😀b c)" "(a 😀b^ c)")
  (is-edit "forward-delete" "(😀^😀)" "(😀^)")
  (is-edit "backward-delete" "(😀😀^)" "(😀^)"))

(test paredit-unknown-operation
  "An operation of no name is refused with a reason."
  (multiple-value-bind (edits selection reason)
      (paredit-edit "x" "levitate" 0 0)
    (is (null edits))
    (is (null selection))
    (is (stringp reason))))

(test paredit-operations-are-named
  "Every operation answers a cursor in empty text without failing."
  (dolist (operation (paredit-operations))
    (finishes (paredit-edit "" operation 0 0))
    (finishes (paredit-edit "(a (b c) d" operation 5 5))))

;;; Square brackets

(test paredit-square-brackets
  "A list written with [ ] is a container like one written with ( )."
  (is-bracket-edit "slurp-forward" "[a ^b] c d" "[a ^b c] d")
  (is-bracket-edit "slurp-forward" "[^] foo" "[^foo]")
  (is-bracket-edit "slurp-forward" "[a ^b" :refused)
  (is-bracket-edit "slurp-backward" "x [a ^b]" "[x a ^b]")
  (is-bracket-edit "barf-forward" "[a b ^c]" "[a b] ^c")
  (is-bracket-edit "split" "[a b ^c d]" "[a b]^ [c d]")
  (is-bracket-edit "join" "[a] ^[b]" "[a ^b]")
  (is-bracket-edit "splice" "(a [b ^c d] e)" "(a b ^c d e)")
  (is-bracket-edit "raise" "(a [b ^c d] e)" "(a ^c e)")
  (is-bracket-edit "forward-up" "(a [b ^c] d)" "(a [b c]^ d)")
  (is-bracket-edit "backward-delete" "(a [b]^ c)" "(a [b^] c)")
  (is-bracket-edit "backward-delete" "(a [^] b)" "(a ^ b)")
  (is-bracket-edit "forward-delete" "(a ^[b] c)" "(a [^b] c)"))
